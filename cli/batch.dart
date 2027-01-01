import 'package:crypto/crypto.dart';

import 'dart:convert';
import 'dart:io';

import '../desktop/lib/core/core.dart';
import 'workflow.dart';

List<Json> readCases(String path, {void Function(Json)? validate}) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file)
    throw FormatException('Expected regular JSON Lines file.');
  final handle = File(path).openSync();
  late String text;
  try {
    final bytes = handle.readSync(1048577);
    if (bytes.length > 1048576) throw FormatException('File exceeds 1 MiB.');
    text = utf8.decode(bytes);
  } finally {
    handle.closeSync();
  }
  final rows = <Json>[];
  final ids = <String>{};
  for (final line in const LineSplitter().convert(text)) {
    if (rows.length == 100)
      throw FormatException('At most 100 records allowed.');
    try {
      final row = jsonDecode(line);
      if (row is! Json || row.length != (validate == null ? 2 : 3))
        throw FormatException();
      final id = row['id'], input = row['input'];
      if (id is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{1,60}$').hasMatch(id) ||
          !ids.add(id) ||
          input is! String ||
          input.trim().isEmpty ||
          utf8.encode(input).length > 65536)
        throw FormatException();
      validate?.call(row);
      rows.add(row);
    } on FormatException {
      throw FormatException(
        'Invalid or duplicate record at line ${rows.length + 1}.',
      );
    }
  }
  if (rows.isEmpty) throw FormatException('Expected input records.');
  return rows;
}

typedef CaseResult = ({String id, bool ok, Object? output});
Stream<CaseResult> runCases(
  Workflow flow,
  List<Json> rows,
  Uri origin,
  String model,
) async* {
  if (!flow.steps.any((s) => s.needs.contains('stdin')))
    throw FormatException('Workflow must accept stdin.');
  for (final row in rows) {
    final id = row['id'] as String;
    try {
      final result = await flow.run(
        origin: origin,
        model: model,
        json: true,
        input: Stream.value(utf8.encode(row['input'])),
      );
      yield (id: id, ok: true, output: jsonDecode(result)['output'] as Object);
    } on StateError {
      yield (id: id, ok: false, output: null);
    }
  }
}

Future<bool> batchCommand(
  String workflow,
  String file,
  void Function(String) emit, {
  Uri? origin,
  int? maxRequests,
}) async {
  final flow = Workflow.read(workflow);
  final rows = readCases(file);
  flow.checkBudget(maxRequests, records: rows.length);
  final env = Platform.environment;
  var ok = true;
  await for (final result in runCases(
    flow,
    rows,
    origin ?? ollamaOrigin(env['DAI_OLLAMA_URL']),
    env['OLLAMA_MODEL'] ?? 'qwen3:4b',
  )) {
    if (!result.ok) ok = false;
    emit(
      jsonEncode({
        'id': result.id,
        'ok': result.ok,
        if (result.ok) 'output': result.output,
      }),
    );
  }
  return ok;
}

void validateExpectation(Json row, Map<String, String>? fields) {
  final expected = row['expect'];
  if (expected is! Json || expected.length != 1) throw FormatException();
  if (fields == null) {
    final text = expected.values.single;
    if (!const {'contains', 'equals'}.contains(expected.keys.single) ||
        text is! String ||
        text.trim().isEmpty)
      throw FormatException();
  } else {
    final subset = expected['fields'];
    if (subset is! Json ||
        subset.isEmpty ||
        !subset.keys.every(fields.containsKey))
      throw FormatException();
    validateAnswer(jsonEncode(subset), {
      for (final key in subset.keys) key: fields[key]!,
    });
  }
}

bool matchesExpectation(Json expected, Object output) {
  if (output is String) {
    return expected.containsKey('contains')
        ? output.contains(expected['contains'] as String)
        : output == expected['equals'];
  }
  final actual = output as Json;
  return (expected['fields'] as Json).entries.every(
    (entry) => actual[entry.key] == entry.value,
  );
}

Future<Json> evaluateWorkflow(
  String workflow,
  String file, {
  Uri? origin,
  int? maxRequests,
  bool checkOnly = false,
}) async {
  final plan = loadEvaluation(workflow, file);
  return evaluateCases(
    plan.flow,
    plan.rows,
    origin: origin,
    maxRequests: maxRequests,
    checkOnly: checkOnly,
  );
}

({Workflow flow, List<Json> rows}) loadEvaluation(
  String workflow,
  String file,
) {
  final flow = Workflow.read(workflow);
  if (!flow.steps.any((s) => s.needs.contains('stdin')))
    throw FormatException('Workflow must accept stdin.');
  final rows = readCases(
    file,
    validate: (row) => validateExpectation(row, flow.steps.last.output),
  );
  return (flow: flow, rows: rows);
}

Future<Json> evaluateCases(
  Workflow flow,
  List<Json> rows, {
  Uri? origin,
  int? maxRequests,
  bool checkOnly = false,
}) async {
  flow.checkBudget(maxRequests, records: rows.length);
  if (checkOnly)
    return {
      'valid': true,
      'total': rows.length,
      'maxRequests': rows.length * flow.steps.length,
    };
  final env = Platform.environment;
  final cases = <Json>[];
  var passed = 0, errors = 0;
  await for (final result in runCases(
    flow,
    rows,
    origin ?? ollamaOrigin(env['DAI_OLLAMA_URL']),
    env['OLLAMA_MODEL'] ?? 'qwen3:4b',
  )) {
    final ok =
        result.ok &&
        matchesExpectation(rows[cases.length]['expect'], result.output!);
    if (ok) passed++;
    if (!result.ok) errors++;
    cases.add({
      'id': result.id,
      'status': ok
          ? 'passed'
          : result.ok
          ? 'mismatch'
          : 'error',
    });
  }
  return {
    'total': rows.length,
    'caseSet': caseSet(rows),
    'passed': passed,
    'mismatches': rows.length - passed - errors,
    'errors': errors,
    'cases': cases,
  };
}

String caseSet(List<Json> rows) {
  final sorted = List.of(rows)
    ..sort((a, b) => (a['id'] as String).compareTo(b['id']));
  return sha256
      .convert(
        utf8.encode(
          jsonEncode([
            for (final row in sorted) [row['id'], row['input'], row['expect']],
          ]),
        ),
      )
      .toString();
}

Json readReport(String path) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file)
    throw FormatException('Expected regular report.');
  final handle = File(path).openSync();
  try {
    final bytes = handle.readSync(65537);
    if (bytes.length <= 65536) {
      final data = jsonDecode(utf8.decode(bytes));
      if (data is Json) return data;
    }
  } on FormatException {
    throw FormatException('Invalid report JSON.');
  } finally {
    handle.closeSync();
  }
  throw FormatException('Invalid or oversized report.');
}

Json compareReports(Json before, Json after) {
  const invalid = FormatException('Expected compatible evaluation reports.');
  Map<String, String> index(Json report) {
    final list = report['cases'];
    final digest = report['caseSet'];
    if (list is! List ||
        list.isEmpty ||
        list.length > 100 ||
        digest is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest))
      throw invalid;
    final out = <String, String>{};
    for (final item in list) {
      if (item is! Json) throw invalid;
      final id = item['id'], status = item['status'];
      if (id is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{1,60}$').hasMatch(id) ||
          out.containsKey(id) ||
          status is! String ||
          !const {'passed', 'mismatch', 'error'}.contains(status))
        throw invalid;
      out[id] = status;
    }
    int count(String state) => out.values.where((v) => v == state).length;
    if (report['total'] != out.length ||
        report['passed'] != count('passed') ||
        report['mismatches'] != count('mismatch') ||
        report['errors'] != count('error'))
      throw invalid;
    return out;
  }

  final a = index(before), b = index(after);
  if (before['caseSet'] != after['caseSet'] ||
      a.length != b.length ||
      !a.keys.every(b.containsKey))
    throw invalid;
  const rank = {'error': 0, 'mismatch': 1, 'passed': 2};
  final worse = <String>[], better = <String>[];
  for (final id in a.keys.toList()..sort()) {
    final delta = rank[b[id]]! - rank[a[id]]!;
    if (delta < 0) worse.add(id);
    if (delta > 0) better.add(id);
  }
  return {
    'regressions': worse,
    'improvements': better,
    'unchanged': a.length - worse.length - better.length,
  };
}

Future<Json> evaluateSuite(
  String path, {
  int? maxRequests,
  bool checkOnly = false,
  Uri? origin,
}) async {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.directory)
    throw FormatException('Expected a suite directory.');
  final plans = <String, ({Workflow flow, List<Json> rows})>{};
  var total = 0, requests = 0;
  await for (final entry in Directory(path).list(followLinks: false)) {
    final name = entry.path.split(Platform.pathSeparator).last;
    if (entry is! Directory ||
        !RegExp(r'^[A-Za-z0-9_-]{1,60}$').hasMatch(name) ||
        plans.length >= 16)
      throw FormatException('Expected up to 16 named workflow directories.');
    final plan = loadEvaluation(
      '${entry.path}/workflow.json',
      '${entry.path}/cases.jsonl',
    );
    plans[name] = plan;
    total += plan.rows.length;
    requests += plan.rows.length * plan.flow.steps.length;
  }
  if (plans.isEmpty || total > 100)
    throw FormatException('Expected 1 to 100 cases per suite.');
  if (maxRequests != null && maxRequests < requests)
    throw StateError(
      'Suite requires up to $requests model requests. Request limit exceeded.',
    );
  final names = plans.keys.toList()..sort();
  if (checkOnly)
    return {
      'valid': true,
      'total': total,
      'maxRequests': requests,
      'workflows': names,
    };
  final reports = <String, Json>{};
  int passed = 0, errors = 0;
  for (final name in names) {
    final plan = plans[name]!;
    final report = await evaluateCases(plan.flow, plan.rows, origin: origin);
    reports[name] = report;
    passed += report['passed'] as int;
    errors += report['errors'] as int;
  }
  return {
    'total': total,
    'passed': passed,
    'errors': errors,
    'mismatches': total - passed - errors,
    'workflows': reports,
  };
}
