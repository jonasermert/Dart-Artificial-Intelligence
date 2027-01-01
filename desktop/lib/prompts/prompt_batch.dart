import 'package:crypto/crypto.dart';

import 'dart:convert';
import 'dart:io';

import '../core/core.dart';
import '../knowledge/knowledge.dart' show readObject;
import 'prompt_template.dart';

const batchPromptHelp = '''dai prompt batch markdown TEMPLATE INPUT REPORT
dai prompt batch retry TEMPLATE INPUT REPORT
dai prompt batch run TEMPLATE INPUT --max-requests N --approve DIGEST
dai prompt batch preview TEMPLATE INPUT --max-requests N
dai prompt batch compare BEFORE AFTER INPUT
dai prompt batch duplicates TEMPLATE INPUT
dai prompt batch select TEMPLATE INPUT ID [ID ...]
dai prompt batch inspect TEMPLATE INPUT''';

typedef PromptRow = ({String id, Map<String, String> values, String task});

class PromptBatch {
  final List<PromptRow> rows;
  PromptBatch._(this.rows);
  factory PromptBatch.open(String template, String input) => PromptBatch.parse(
    PromptTemplate.open(template),
    readObject(File(input), 262144),
  );

  factory PromptBatch.parse(PromptTemplate template, Json source) {
    const invalid = FormatException(
      'Expected schema 1 with 1 to 20 distinct prompt rows.',
    );
    final items = source['rows'];
    if (source.length != 2 ||
        source['schema'] is! int ||
        source['schema'] != 1 ||
        items is! List ||
        items.isEmpty ||
        items.length > 20)
      throw invalid;
    final rows = <PromptRow>[];
    final seen = <String>{};
    var total = 0;
    for (final item in items) {
      if (item is! Json || item.length != 2 || item['values'] is! Json)
        throw invalid;
      final id = item['id'];
      if (id is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{1,48}$').hasMatch(id) ||
          !seen.add(id))
        throw invalid;
      final task = template.render(item['values']);
      promptFlow(task);
      total += utf8.encode(task).length;
      if (total > 262144)
        throw FormatException('Rendered tasks exceed 256 KiB.');
      rows.add((
        id: id,
        values: Map<String, String>.unmodifiable(item['values']),
        task: task,
      ));
    }
    return PromptBatch._(List.unmodifiable(rows));
  }
  Json get inspection => {
    'requests': rows.length,
    'rows': [
      for (final row in rows)
        {'id': row.id, 'bytes': utf8.encode(row.task).length},
    ],
  };
}

Future<String> batchPromptCommand(List<String> args) async {
  switch (args) {
    case []:
    case ['--help']:
      return batchPromptHelp;
    case ['inspect', final path, final input]:
      return jsonEncode(PromptBatch.open(path, input).inspection);
    case ['select', final path, final input, ...final ids]:
      return jsonEncode(PromptBatch.open(path, input).select(ids));
    case ['duplicates', final path, final input]:
      return jsonEncode(PromptBatch.open(path, input).duplicates);
    case ['compare', final before, final after, final input]:
      return jsonEncode(
        compareTemplates(
          PromptTemplate.open(before),
          PromptTemplate.open(after),
          readObject(File(input), 262144),
        ),
      );
    case ['preview', final path, final input, '--max-requests', final cap]:
      return jsonEncode(BatchReview.open(path, input, cap).preview);
    case [
      'run',
      final path,
      final input,
      '--max-requests',
      final cap,
      '--approve',
      final approval,
    ]:
      final report = await BatchReview.open(path, input, cap).execute(approval);
      if (report['failed'] != 0) exitCode = 1;
      return jsonEncode(report);
    case ['retry', final path, final input, final report]:
      return jsonEncode(
        PromptBatch.open(path, input).retry(readObject(File(report), 8388608)),
      );
    case ['markdown', final path, final input, final report]:
      return PromptBatch.open(
        path,
        input,
      ).markdown(readObject(File(report), 8388608));
    default:
      throw FormatException(batchPromptHelp);
  }
}

extension BatchSelection on PromptBatch {
  Json select(List<String> ids) {
    final wanted = ids.toSet();
    final selected = [
      for (final row in rows)
        if (wanted.contains(row.id)) {'id': row.id, 'values': row.values},
    ];
    if (ids.isEmpty || selected.length != ids.length)
      throw FormatException('Choose distinct known row IDs.');
    return {'schema': 1, 'rows': selected};
  }
}

extension BatchDuplicates on PromptBatch {
  List<List<String>> get duplicates {
    final groups = <String, List<String>>{};
    for (final row in rows) {
      groups.putIfAbsent(row.task, () => []).add(row.id);
    }
    return groups.values.where((group) => group.length > 1).toList();
  }
}

Json compareTemplates(PromptTemplate before, PromptTemplate after, Json input) {
  final old = PromptBatch.parse(before, input),
      updated = PromptBatch.parse(after, input);
  final changes = <Json>[];
  for (final (index, row) in old.rows.indexed) {
    final next = updated.rows[index];
    if (row.task != next.task)
      changes.add({
        'id': row.id,
        'deltaBytes':
            utf8.encode(next.task).length - utf8.encode(row.task).length,
      });
  }
  return {'total': old.rows.length, 'changes': changes};
}

String _fingerprint(Object value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

extension BatchIdentity on PromptBatch {
  List<Json> get tasks => [
    for (final row in rows) {'id': row.id, 'task': row.task},
  ];
  String get fingerprint => _fingerprint(tasks);
}

class BatchReview {
  final PromptBatch batch;
  final Uri origin;
  final String model;
  final int limit;
  BatchReview(this.batch, this.origin, this.model, this.limit) {
    if (limit < batch.rows.length || limit > 20)
      throw FormatException(
        'Choose a request limit covering all rows, up to 20.',
      );
    if (model.trim().isEmpty || model.length > 256)
      throw FormatException('Invalid model.');
  }
  factory BatchReview.open(String path, String input, String cap) =>
      BatchReview(
        PromptBatch.open(path, input),
        ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']),
        Platform.environment['OLLAMA_MODEL'] ?? 'qwen3:4b',
        int.tryParse(cap, radix: 10) ?? 0,
      );
  Json get plan => {
    'schema': 1,
    'origin': origin.toString(),
    'model': model,
    'requests': batch.rows.length,
    'maxRequests': limit,
    'tasks': batch.tasks,
  };
  String get digest => _fingerprint(plan);
  Json get preview => {...plan, 'digest': digest};
}

extension ExecuteBatch on BatchReview {
  Future<Json> execute(String approval) {
    if (approval != digest)
      throw FormatException('Preview the current batch before running.');
    return _send();
  }

  Future<Json> _send() async {
    final results = <Json>[];
    var failed = 0;
    for (final row in batch.rows) {
      final request = PromptReview(row.task, model, origin);
      try {
        final answer = jsonDecode(await request.execute(request.digest));
        results.add({'id': row.id, 'output': answer['output']});
      } on StateError {
        failed++;
        results.add({'id': row.id, 'error': 'model_error'});
      }
    }
    return {
      'schema': 1,
      'batch': batch.fingerprint,
      'failed': failed,
      'results': results,
    };
  }
}

extension BatchRecovery on PromptBatch {
  List<Json> validateReport(Json report) {
    const invalid = FormatException('Invalid report or batch changed.');
    final items = report['results'];
    if (report.length != 4 ||
        report['schema'] is! int ||
        report['schema'] != 1 ||
        report['batch'] != fingerprint ||
        report['failed'] is! int ||
        items is! List ||
        items.length != rows.length)
      throw invalid;
    int failures = 0;
    for (final (i, item) in items.indexed) {
      if (item is! Json || item.length != 2 || item['id'] != rows[i].id)
        throw invalid;
      if (item['error'] == 'model_error') {
        failures++;
        continue;
      }
      final value = item['output'];
      if (value is! String ||
          value.trim().isEmpty ||
          utf8.encode(value).length > 65536)
        throw invalid;
    }
    if (failures != report['failed']) throw invalid;
    return items.cast<Json>();
  }

  Json retry(Json report) {
    final items = validateReport(report);
    final ids = [
      for (final item in items)
        if (item.containsKey('error')) item['id'] as String,
    ];
    if (ids.isEmpty) throw FormatException('No failed rows to retry.');
    return select(ids);
  }
}

extension BatchMarkdown on PromptBatch {
  String markdown(Json report) {
    final items = validateReport(report);
    final out = StringBuffer('# Batch results\n\n');
    out.writeln("${items.length} requests · ${report['failed']} failed\n");
    for (final item in items) {
      out.writeln("## `${item['id']}`\n");
      if (item.containsKey('error')) {
        out.writeln('Model request failed.');
      } else {
        for (final line in const LineSplitter().convert(item['output'])) {
          out.writeln('    ${clean(line)}');
        }
      }
      out.writeln();
    }
    return out.toString().trimRight();
  }
}
