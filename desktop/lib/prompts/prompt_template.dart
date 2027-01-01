import 'package:crypto/crypto.dart';

import '../workflows/workflow.dart';

import 'dart:convert';
import 'dart:io';

import '../core/core.dart';
import '../knowledge/knowledge.dart' show readObject;

const promptHelp = '''dai prompt check TEMPLATE CASES
dai prompt run TEMPLATE VALUES --approve DIGEST
dai prompt preview TEMPLATE VALUES
dai prompt workflow TEMPLATE VALUES
dai prompt list DIRECTORY
dai prompt init PARENT
dai prompt render TEMPLATE VALUES
dai prompt inspect TEMPLATE''';

class PromptTemplate {
  final String name, body;
  final List<String> fields;
  static final slot = RegExp(r'\{\{([a-z][a-z0-9_]{0,39})\}\}');
  PromptTemplate._(this.name, this.body, this.fields);
  factory PromptTemplate.open(String path) =>
      PromptTemplate.parse(readObject(File(path), 32768));
  factory PromptTemplate.parse(Json obj) {
    final name = obj['name'], body = obj['template'];
    if (obj.length != 3 ||
        obj['schema'] is! int ||
        obj['schema'] != 1 ||
        name is! String ||
        !RegExp(r'^[a-z][a-z0-9_-]{0,47}$').hasMatch(name) ||
        body is! String ||
        body.trim().isEmpty ||
        utf8.encode(body).length > 16384)
      throw FormatException('Invalid prompt template.');
    final rest = body.replaceAll(slot, '');
    final fields = slot.allMatches(body).map((m) => m[1]!).toSet();
    if (rest.contains('{{') ||
        rest.contains('}}') ||
        body.contains('{{{') ||
        body.contains('}}}') ||
        fields.isEmpty ||
        fields.length > 16)
      throw FormatException('Use 1 to 16 distinct {{field}} names.');
    return PromptTemplate._(name, body, List.unmodifiable(fields));
  }
  Json get info => {'name': name, 'fields': fields};
}

Future<String> promptCommand(List<String> args) async {
  switch (args) {
    case []:
    case ['--help']:
      return promptHelp;
    case ['inspect', final path]:
      return jsonEncode(PromptTemplate.open(path).info);
    case ['render', final path, final input]:
      return jsonEncode({'task': renderFiles(path, input)});
    case ['init', final parent]:
      return jsonEncode({'directory': createStarter(Directory(parent)).path});
    case ['list', final folder]:
      return jsonEncode(promptCatalog(Directory(folder)));
    case ['workflow', final path, final input]:
      return jsonEncode(promptFlow(renderFiles(path, input)));
    case ['preview', final path, final input]:
      return jsonEncode(PromptReview.open(path, input).report);
    case ['run', final path, final input, '--approve', final approval]:
      return PromptReview.open(path, input).execute(approval);
    case ['check', final path, final cases]:
      final report = PromptTemplate.open(path)
          .verifyCases(readObject(File(cases), 262144));
      if (report['passed'] != report['total']) exitCode = 1;
      return jsonEncode(report);
    default:
      throw FormatException(promptHelp);
  }
}

String renderFiles(String path, String input) =>
    PromptTemplate.open(path).render(readObject(File(input), 32768));

extension RenderTemplate on PromptTemplate {
  String render(Json values) {
    if (values.length != fields.length ||
        fields.any(
          (field) =>
              values[field] is! String ||
              (values[field] as String).trim().isEmpty ||
              utf8.encode(values[field]).length > 4096,
        ))
      throw FormatException(
        'Supply exactly the required string values, up to 4096 bytes each.',
      );
    var size = utf8.encode(body).length;
    final result = body.replaceAllMapped(PromptTemplate.slot, (m) {
      final value = values[m[1]] as String;
      size += utf8.encode(value).length - m[0]!.length;
      if (size > 32768)
        throw FormatException('Rendered prompt exceeds 32 KiB.');
      return value;
    });
    return result;
  }
}

Directory createStarter(Directory parent) {
  final dir = parent.createTempSync('dai-prompts-');
  try {
    void write(String name, String body, Json values) {
      final config = {'schema': 1, 'name': name, 'template': body};
      PromptTemplate.parse(config).render(values);
      File('${dir.path}/$name.prompt.json')
          .writeAsStringSync(jsonEncode(config));
      File('${dir.path}/$name.values.json')
          .writeAsStringSync(jsonEncode(values));
    }

    write('lesson', 'Explain {{topic}} to {{audience}}.', {
      'topic': 'clouds',
      'audience': 'students',
    });
    write('rewrite', 'Rewrite this in a {{tone}} tone.\n{{text}}', {
      'tone': 'friendly',
      'text': 'Please return the keys.',
    });
    return dir;
  } catch (_) {
    dir.deleteSync(recursive: true);
    rethrow;
  }
}

List<Json> promptCatalog(Directory dir) {
  if (FileSystemEntity.typeSync(dir.path, followLinks: false) !=
      FileSystemEntityType.directory)
    throw FormatException('Expected a local directory.');
  final entries = dir.listSync(followLinks: false);
  if (entries.length > 256)
    throw FormatException('Catalog exceeds 256 entries.');
  final items = <String, Json>{};
  for (final file in entries) {
    final base = file.uri.pathSegments.last;
    if (base.startsWith('.') || !base.endsWith('.prompt.json')) continue;
    if (file is! File || items.length >= 64)
      throw FormatException('Expected up to 64 regular templates.');
    final prompt = PromptTemplate.open(file.path);
    if (items.containsKey(prompt.name))
      throw FormatException('Duplicate prompt name.');
    items[prompt.name] = {
      ...prompt.info,
      'file': file.path.split(Platform.pathSeparator).last,
    };
  }
  return (items.keys.toList()..sort()).map((k) => items[k]!).toList();
}

Json promptFlow(String task) {
  final config = {
    'schema': 1,
    'steps': [
      {'id': 'response', 'prompt': task},
    ],
  };
  Workflow.parse(config);
  if (utf8.encode(jsonEncode(config)).length >= 65536)
    throw FormatException('Encoded workflow is too large.');
  return config;
}

class PromptReview {
  final String task, model;
  final Uri origin;
  PromptReview(this.task, this.model, this.origin) {
    promptFlow(task);
    if (model.trim().isEmpty || model.length > 256)
      throw FormatException('Invalid model.');
  }
  factory PromptReview.open(String path, String input) => PromptReview(
    renderFiles(path, input),
    Platform.environment['OLLAMA_MODEL'] ?? 'qwen3:4b',
    ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']),
  );
  Json get payload => {
    'schema': 1,
    'origin': origin.toString(),
    'model': model,
    'task': task,
    'requests': 1,
  };
  String get digest =>
      sha256.convert(utf8.encode(jsonEncode(payload))).toString();
  Json get report => {...payload, 'digest': digest};
}

extension RunPrompt on PromptReview {
  Future<String> execute(String approval) {
    if (approval != digest)
      throw FormatException(
        'Review the current task, model and destination first.',
      );
    return Workflow.parse(promptFlow(task))
        .run(origin: origin, model: model, json: true, maxRequests: 1);
  }
}

extension PromptCases on PromptTemplate {
  Json verifyCases(Json suite) {
    const invalid = FormatException(
      'Expected schema 1 with 1 to 50 distinct prompt cases.',
    );
    final rows = suite['cases'];
    if (suite.length != 2 ||
        suite['schema'] is! int ||
        suite['schema'] != 1 ||
        rows is! List ||
        rows.isEmpty ||
        rows.length > 50)
      throw invalid;
    final results = <String, bool>{};
    for (final row in rows) {
      if (row is! Json ||
          row.length != 3 ||
          row['expected'] is! String ||
          row['values'] is! Json)
        throw invalid;
      final id = row['id'];
      if (id is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{1,48}$').hasMatch(id) ||
          results.containsKey(id))
        throw invalid;
      results[id] = render(row['values']) == row['expected'];
    }
    return {
      'total': rows.length,
      'passed': results.values.where((v) => v).length,
      'results': results,
    };
  }
}
