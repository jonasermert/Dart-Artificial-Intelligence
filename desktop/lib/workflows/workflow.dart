import 'dart:async' show TimeoutException;
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../core/core.dart';
import '../delivery/delivery_support.dart' show TransientModelError;
import '../chat/ollama_chat.dart';
export '../chat/ollama_chat.dart' show validateAnswer;

const workflowHelp = '''dai workflow init decision|summary PARENT
dai workflow inspect FILE [--mermaid]
dai workflow plan FILE [--target ID] [--json]
dai workflow run FILE [--events] [--max-requests N] [--target ID] [--stdin] [--json] [--checkpoint PARENT | --resume FOLDER]''';
const _maxBytes = 65536;
typedef StepSpec = ({
  String id,
  String prompt,
  List<String> needs,
  Map<String, String>? output,
});

class Workflow {
  final List<StepSpec> steps;
  final int parallelism;
  Workflow._(this.steps, this.parallelism);

  factory Workflow.read(String path) {
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FormatException('Expected a regular workflow file.');
    }
    final handle = File(path).openSync();
    try {
      final bytes = handle.readSync(_maxBytes + 1);
      if (bytes.length > _maxBytes)
        throw FormatException('Workflow exceeds 64 KiB.');
      dynamic value;
      try {
        value = jsonDecode(utf8.decode(bytes));
      } on FormatException {
        throw FormatException('Expected UTF-8 workflow JSON.');
      }
      return Workflow.parse(value);
    } finally {
      handle.closeSync();
    }
  }

  factory Workflow.parse(dynamic value) {
    if (value is! Json ||
        value.keys.any(
          (key) => !const {'schema', 'steps', 'parallelism'}.contains(key),
        ) ||
        value['schema'] is! int ||
        value['schema'] != 1 ||
        value['steps'] is! List)
      throw FormatException('Expected workflow schema 1 and steps.');
    final limit = value.containsKey('parallelism') ? value['parallelism'] : 1;
    if (limit is! int || limit < 1 || limit > 4)
      throw FormatException('Expected parallelism from 1 to 4.');
    final rows = value['steps'] as List;
    if (rows.isEmpty || rows.length > 12)
      throw FormatException('Expected 1 to 12 steps.');
    final seen = <String>{'stdin'};
    final steps = <StepSpec>[];
    for (final (index, row) in rows.indexed) {
      final invalid = FormatException(
        'Invalid step ${index + 1}. Check its fields, ID, prompt and dependencies.',
      );
      if (row is! Json ||
          row.keys.any(
            (key) => !const {'id', 'prompt', 'needs', 'output'}.contains(key),
          ))
        throw invalid;
      final id = row['id'],
          prompt = row['prompt'],
          needs = row.containsKey('needs') ? row['needs'] : [];
      if (id is! String ||
          !RegExp(r'^[a-z][a-z0-9_-]{0,39}$').hasMatch(id) ||
          seen.contains(id) ||
          prompt is! String ||
          prompt.trim().isEmpty ||
          needs is! List ||
          needs.any((key) => key is! String || !seen.contains(key)) ||
          needs.toSet().length != needs.length)
        throw invalid;
      final spec = row['output'];
      if (row.containsKey('output') &&
          (spec is! Json ||
              spec.isEmpty ||
              spec.length > 32 ||
              spec.entries.any(
                (e) =>
                    !RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,63}$').hasMatch(e.key) ||
                    !const {
                      'string',
                      'number',
                      'integer',
                      'boolean',
                    }.contains(e.value),
              )))
        throw invalid;
      seen.add(id);
      steps.add((
        id: id,
        output: spec == null ? null : Map<String, String>.unmodifiable(spec),
        prompt: prompt,
        needs: List<String>.unmodifiable(needs),
      ));
    }
    return Workflow._(List.unmodifiable(steps), limit);
  }

  Set<String> ancestors(String target) {
    if (!steps.any((s) => s.id == target))
      throw FormatException('Unknown target step.');
    final keep = {target};
    for (final s in steps.reversed) {
      if (keep.contains(s.id)) keep.addAll(s.needs);
    }
    return keep;
  }

  Workflow select(String? target) {
    if (target == null) return this;
    final keep = ancestors(target);
    return Workflow._(
      List.unmodifiable(steps.where((step) => keep.contains(step.id))),
      parallelism,
    );
  }

  Json inspection() {
    final used = ancestors(steps.last.id);
    final exposed = {'stdin'};
    final indirect = <String>[], direct = <String>[];
    for (final s in steps) {
      if (!s.needs.any(exposed.contains)) continue;
      exposed.add(s.id);
      (s.needs.contains('stdin') ? direct : indirect).add(s.id);
    }
    return {
      'final': steps.last.id,
      'requests': steps.length,
      'parallelism': parallelism,
      'directInput': direct,
      'indirectInput': indirect,
      'unused': [
        for (final s in steps)
          if (!used.contains(s.id)) s.id,
      ],
    };
  }

  String diagram() {
    final nodes = ['stdin', ...steps.map((s) => s.id)];
    String node(String id) => 'n${nodes.indexOf(id)}';
    return [
      'flowchart TD',
      if (steps.any((s) => s.needs.contains('stdin'))) '  n0["stdin"]',
      for (final step in steps) ...[
        '  ${node(step.id)}["${step.id}"]',
        for (final key in step.needs) '  ${node(key)} --> ${node(step.id)}',
      ],
    ].join('\n');
  }

  void checkBudget(int? maximum, {int records = 1}) {
    final requests = steps.length * records;
    if (maximum != null && (maximum < 1 || maximum < requests))
      throw StateError(
        'This plan needs up to $requests model requests. Request limit exceeded.',
      );
  }

  Future<String> run({
    bool preserveWorkerErrors = false,
    int? maxRequests,
    required Uri origin,
    required String model,
    required bool json,
    Stream<List<int>>? input,
    Directory? checkpoint,
    Directory? resume,
    void Function(String)? onCreated,
    RunControl? control,
    void Function(Json)? onEvent,
  }) async {
    checkBudget(maxRequests);
    final wantsInput = steps.any((s) => s.needs.contains('stdin'));
    if (wantsInput != (input != null))
      throw FormatException(
        wantsInput
            ? 'This workflow requires --stdin.'
            : 'No step requests stdin.',
      );
    final results = <String, String>{};
    if (input != null) {
      final bytes = <int>[];
      await for (final chunk in input) {
        if (bytes.length + chunk.length > _maxBytes)
          throw FormatException('Input exceeds 64 KiB.');
        bytes.addAll(chunk);
      }
      try {
        results['stdin'] = utf8.decode(bytes);
      } on FormatException {
        throw FormatException('Expected UTF-8 input.');
      }
      if (results['stdin']!.trim().isEmpty)
        throw FormatException('Empty input.');
    }
    final run = control ?? RunControl();
    final digest = _hash([
      origin.toString(),
      model,
      results['stdin'],
      for (final s in steps)
        [s.id, s.prompt, s.needs, if (s.output != null) s.output],
    ]);
    final clock = Stopwatch()..start();
    void event(String id, String state) => onEvent?.call({
      'step': id,
      'state': state,
      'elapsedMs': clock.elapsedMilliseconds,
    });
    final journal = _Journal.open(checkpoint, resume);
    try {
      if (journal != null) {
        if (resume != null) {
          results.addAll(journal.load(digest, steps));
          for (final step in steps.where((s) => results.containsKey(s.id))) {
            event(step.id, 'reused');
          }
        } else {
          journal.save(digest, results);
          onCreated?.call(journal.dir.path);
        }
      }
      Future<void> execute(StepSpec step) async {
        run.check();
        event(step.id, 'started');
        final messages = workflowMessages(step.prompt, step.output, {
          for (final id in step.needs) id: results[id]!,
        });
        try {
          run.check();
          final text = await ollamaChat(
            origin,
            model,
            messages,
            run.clients,
            step.output,
          );
          results[step.id] = validateAnswer(text, step.output);
        } catch (error) {
          run.check();
          if (preserveWorkerErrors &&
              (error is SocketException ||
                  error is TimeoutException ||
                  error is TransientModelError))
            rethrow;
          throw StateError(
            'Workflow stopped at ${step.id}. Check the model, response limits and connection.',
          );
        }
        run.check();
        journal?.save(digest, results);
        event(step.id, 'completed');
      }

      final pending = steps
          .where((step) => !results.containsKey(step.id))
          .toList();
      while (pending.isNotEmpty) {
        run.check();
        final ready = pending
            .where((step) => step.needs.every(results.containsKey))
            .take(parallelism)
            .toList();
        if (ready.isEmpty) throw StateError('Unresolved dependencies.');
        Object? failure;
        await Future.wait(
          ready.map((step) async {
            try {
              await execute(step);
            } catch (e) {
              event(
                step.id,
                run.cancelled || failure != null ? 'cancelled' : 'failed',
              );
              failure ??= e;
              run.abortGroup();
            }
          }),
        );
        if (failure != null) throw failure!;
        pending.removeWhere(ready.contains);
      }
      final last = steps.last.id;
      return json
          ? jsonEncode({
              'step': last,
              'output': steps.last.output == null
                  ? results[last]
                  : jsonDecode(results[last]!),
            })
          : clean(results[last]!);
    } finally {
      journal?.lock.closeSync();
    }
  }

  String plan(bool json) => json
      ? jsonEncode({
          'schema': 1,
          'parallelism': parallelism,
          'steps': [
            for (final s in steps)
              {
                'id': s.id,
                'needs': s.needs,
                if (s.output != null) 'output': s.output,
              },
          ],
        })
      : steps
            .map(
              (s) =>
                  '${s.id} <- ${s.needs.isEmpty ? "none" : s.needs.join(", ")}',
            )
            .join('\n');
}

String? takeOption(List<String> options, String key) {
  final index = options.indexOf(key);
  if (index < 0) return null;
  if (index + 1 >= options.length ||
      options[index + 1].startsWith('--') ||
      options[index + 1].isEmpty ||
      options.lastIndexOf(key) != index)
    throw FormatException(workflowHelp);
  final value = options[index + 1];
  options.removeRange(index, index + 2);
  return value;
}

int? takeBudget(List<String> options) {
  final value = takeOption(options, '--max-requests');
  if (value == null) return null;
  final budget = int.tryParse(value, radix: 10);
  if (budget == null || budget < 1)
    throw FormatException('Expected a positive request limit.');
  return budget;
}

Future<String> workflowCommand(List<String> args) async {
  switch (args) {
    case ['init', final kind, final parent]:
      return createKit(kind, Directory(parent)).path;
    case ['inspect', final path]:
      return jsonEncode(Workflow.read(path).inspection());
    case ['inspect', final path, '--mermaid']:
      return Workflow.read(path).diagram();
    case ['plan', final path, ...final flags]:
      final options = List<String>.of(flags);
      final target = takeOption(options, '--target');
      if (options.isEmpty ||
          (options.length == 1 && options.single == '--json'))
        return Workflow.read(path).select(target).plan(options.isNotEmpty);
      throw FormatException(workflowHelp);
    case ['run', final path, ...final flags]:
      Directory? checkpoint, resume;
      final options = List<String>.of(flags);
      final target = takeOption(options, '--target');
      final events = options.remove('--events');
      final budget = takeBudget(options);
      final save = takeOption(options, '--checkpoint'),
          restore = takeOption(options, '--resume');
      if (save != null) checkpoint = Directory(save);
      if (restore != null) resume = Directory(restore);
      if (checkpoint != null && resume != null)
        throw FormatException(workflowHelp);
      if (options.toSet().length != options.length ||
          options.any((f) => f != '--json' && f != '--stdin'))
        throw FormatException(workflowHelp);
      final flow = Workflow.read(path).select(target);
      return flow.run(
        maxRequests: budget,
        onEvent: events ? (value) => stderr.writeln(jsonEncode(value)) : null,
        origin: ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']),
        model: Platform.environment['OLLAMA_MODEL'] ?? 'qwen3:4b',
        checkpoint: checkpoint,
        resume: resume,
        onCreated: (path) => stderr.writeln(
          events
              ? jsonEncode({'state': 'checkpoint', 'folder': path})
              : 'Checkpoint saved in ${clean(path)}',
        ),
        input: options.contains('--stdin') ? stdin : null,
        json: flags.contains('--json'),
      );
    default:
      throw FormatException(workflowHelp);
  }
}

class RunControl {
  final clients = <HttpClient>{};
  bool cancelled = false;
  void check() {
    if (cancelled) throw StateError('Workflow cancelled.');
  }

  void cancel() {
    cancelled = true;
    abortGroup();
  }

  void abortGroup() {
    for (final c in clients) {
      c.close(force: true);
    }
  }
}

String _hash(Object data) =>
    sha256.convert(utf8.encode(jsonEncode(data))).toString();

class _Journal {
  final Directory dir;
  final RandomAccessFile lock;
  _Journal(this.dir, this.lock);
  static _Journal? open(Directory? parent, Directory? resume) {
    if (parent == null && resume == null) return null;
    if (parent != null && resume != null) throw FormatException(workflowHelp);
    final dir = resume ?? parent!.createTempSync('dai-run-');
    if (FileSystemEntity.typeSync(dir.path, followLinks: false) !=
        FileSystemEntityType.directory)
      throw FormatException('Expected a checkpoint directory.');
    final marker = File('${dir.path}/lock');
    if (resume == null) marker.createSync(exclusive: true);
    if (FileSystemEntity.typeSync(marker.path, followLinks: false) !=
        FileSystemEntityType.file)
      throw FormatException('Invalid checkpoint.');
    final lock = marker.openSync(mode: FileMode.append);
    try {
      lock.lockSync();
      return _Journal(dir, lock);
    } catch (_) {
      lock.closeSync();
      rethrow;
    }
  }

  String get path => '${dir.path}/steps.json';
  void save(String digest, Map<String, String> results) {
    final answers = Map.of(results)..remove('stdin');
    final tmp = File('$path.new');
    if (FileSystemEntity.typeSync(tmp.path, followLinks: false) ==
        FileSystemEntityType.file)
      tmp.deleteSync();
    tmp.createSync(exclusive: true);
    tmp.writeAsStringSync(
      jsonEncode({
        'key': digest,
        'answers': answers,
        'checksum': _hash([digest, answers]),
      }),
      flush: true,
    );
    tmp.renameSync(path);
  }

  Map<String, String> load(String digest, List<StepSpec> steps) {
    try {
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file)
        throw FormatException();
      final file = File(path).openSync();
      dynamic data;
      try {
        data = jsonDecode(utf8.decode(file.readSync(5 * 1024 * 1024)));
      } finally {
        file.closeSync();
      }
      final answers = Map<String, String>.from(data['answers']);
      if (data['key'] != digest || data['checksum'] != _hash([digest, answers]))
        throw FormatException();
      final available = {'stdin'};
      for (final step in steps) {
        final answer = answers[step.id];
        if (answer == null) continue;
        if (!available.containsAll(step.needs) ||
            answer.trim().isEmpty ||
            utf8.encode(answer).length > _maxBytes)
          throw FormatException();
        validateAnswer(answer, step.output);
        available.add(step.id);
      }
      if (available.length != answers.length + 1) throw FormatException();
      return answers;
    } catch (_) {
      throw FormatException(
        'Checkpoint damaged or incompatible with this run.',
      );
    }
  }
}

Directory createKit(String kind, Directory parent) {
  final decision = kind == 'decision';
  if (!decision && kind != 'summary') throw FormatException(workflowHelp);
  final definition = {
    'schema': 1,
    'steps': [
      {
        'id': kind,
        'needs': ['stdin'],
        'prompt': decision
            ? 'Identify the decision. Set approved to true only for explicit approval.'
            : 'Summarize in one sentence, preserving dates and names verbatim.',
        if (decision) 'output': {'summary': 'string', 'approved': 'boolean'},
      },
    ],
  };
  Workflow.parse(definition);
  final cases = [
    for (final yes in [true, false])
      {
        'id': yes ? 'accepted' : 'pending',
        'input': yes ? 'Friday was approved.' : 'Monday is a suggestion.',
        'expect': decision
            ? {
                'fields': {'approved': yes},
              }
            : {'contains': yes ? 'Friday' : 'Monday'},
      },
  ];
  final folder = parent.createTempSync('dai-$kind-');
  try {
    File('${folder.path}/workflow.json').writeAsStringSync(
      '${const JsonEncoder.withIndent("  ").convert(definition)}\n',
      flush: true,
    );
    File(
      '${folder.path}/cases.jsonl',
    ).writeAsStringSync('${cases.map(jsonEncode).join("\n")}\n', flush: true);
    return folder;
  } catch (_) {
    folder.deleteSync(recursive: true);
    rethrow;
  }
}
