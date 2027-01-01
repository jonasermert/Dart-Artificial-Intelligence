import 'dart:convert';
import 'dart:io';

import '../desktop/lib/chat/ollama_chat.dart';
import 'delivery/delivery_gate.dart';
import '../desktop/lib/delivery/delivery_support.dart' show deliveryLimits;

import '../packages/dart_evals/lib/dart_evals.dart';

const usage = '''
dai eval run CASES.json [--repeat N] [--record]
dai eval replay RECORDING.json
dai eval compare BEFORE.json AFTER.json
dai eval judge RECORDING.json
dai eval blind RECORDING.json
dai eval review RECORDING.json HUMAN.json
dai eval preflight
dai eval calibrate REVIEWED.json
dai eval benchmark BASE CURRENT BASE_PRICE_PER_CALL CURRENT_PRICE_PER_CALL [--allow-prompt-change]
dai eval gate BASE CURRENT REVIEWED [--allow-prompt-change]
dai eval promote SUITE RECORDING REVIEWED
run, judge, review and gate contact the configured Ollama endpoint. --record includes raw inputs and answers.
Redirect JSON to a private file. Only use trusted datasets.''';

Future<String> command(List<String> args, Model generate, String model) async {
  dynamic read(String path) => jsonDecode(File(path).readAsStringSync());
  final runner = Runner();
  Data result;
  switch (args) {
    case [] || ['--help']:
      return usage;
    case ['run', final path, ...final flags]:
      final record = flags.remove('--record');
      final repeat = switch (flags) {
        [] => 1,
        ['--repeat', final n] => int.tryParse(n) ?? 0,
        _ => throw const FormatException(usage),
      };
      final tasks = (read(path) as List).cast<Data>().map(Task.read).toList();
      if (repeat < 1 || repeat > 100 || tasks.length * repeat > 1000)
        throw const FormatException('Limit 1–100 repeats and 1000 total calls');
      result = await runner.run(
        tasks,
        generate,
        version: model,
        record: record,
        repeat: repeat,
      );
    case ['promote', final suite, final recording, final review]:
      return jsonEncode(
        promoteFailures(
          (read(suite) as List).cast<Data>(),
          read(recording),
          read(review),
        ),
      );
    case ['compare', final a, final b]:
      result = compare(read(a), read(b));
    case ['replay', final path]:
      result = runner.replay(read(path));
    case ['judge', final path]:
      final report = read(path) as Data;
      if (entries(report).length > 1000)
        throw const FormatException('Limit 1000 calls');
      result = await judge(report, generate, version: model);
    case ['blind', final path]:
      return const JsonEncoder.withIndent('  ').convert(_worksheet(read(path)));
    case ['review', final recording, final human]:
      final source = read(recording) as Data;
      final votes = _votes(source, read(human));
      result = await judge(source, generate, version: model);
      for (final label in (result['labels'] as List).cast<Data>()) {
        label['human'] =
            votes[(label['id'] as String, label['attempt'] as int)]!;
      }
    case ['preflight']:
      result = DeliveryEvaluation.environment().preflight(
        deliveryLimits()['calls']!,
      );
    case ['calibrate', final path]:
      result = calibrate((read(path)['labels'] as List).cast<Data>());
    case [
      'benchmark',
      final a,
      final b,
      final oldPrice,
      final newPrice,
      ...final flags,
    ]:
      result = benchmark(
        read(a),
        read(b),
        double.parse(oldPrice),
        double.parse(newPrice),
        allowPromptChange: _allowChange(flags),
      );
    case ['gate', final a, final b, final reviewed, ...final flags]:
      result = await evaluateStages(
        read(a),
        read(b),
        read(reviewed),
        generate,
        model,
        allowPromptChange: _allowChange(flags),
      );
    default:
      throw const FormatException(usage);
  }
  return jsonEncode(result);
}

bool _allowChange(List<String> flags) => switch (flags) {
  [] => false,
  ['--allow-prompt-change'] => true,
  _ => throw const FormatException(usage),
};

/// Also usable directly with the Dart SDK without the desktop dependencies.
Future<void> main(List<String> args) async {
  final model = Platform.environment['OLLAMA_MODEL'] ?? 'qwen3:4b';
  Future<String> generate(String prompt) => isolatedChat(
    ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']),
    model,
    prompt,
  );
  final result = await command(args, generate, model);
  print(result);
  if (args.firstOrNull == 'gate' && jsonDecode(result)['accepted'] != true)
    exitCode = 1;
}

/// Only the question, reference and answer are visible during independent review.
Data _worksheet(Data recording) {
  final trials = verifiedTrials(recording);
  if (trials.any((row) => row.containsKey('error'))) {
    throw const FormatException('Repeat failed generations before reviewing.');
  }
  return {
    'source': recording['time'],
    'answers': [
      for (final row in trials)
        {
          'id': row['id'],
          'attempt': row['attempt'],
          'prompt': row['task']['prompt'],
          'reference': row['task']['expected'],
          'output': row['output'],
          'human': null,
        },
    ],
  };
}

Map<(String, int), bool> _votes(Data recording, Data worksheet) {
  const invalid = FormatException(
    'Complete every human decision for this recording and leave the answers unchanged.',
  );
  final expected = _worksheet(recording);
  final answers = worksheet['answers'];
  if (worksheet['source'] != expected['source'] ||
      answers is! List ||
      answers.length != expected['answers'].length)
    throw invalid;
  final remaining = {
    for (final item in expected['answers'] as List)
      (item['id'] as String, item['attempt'] as int): item as Data,
  };
  final votes = <(String, int), bool>{};
  for (final row in answers) {
    if (row is! Data ||
        row['id'] is! String ||
        row['attempt'] is! int ||
        row['human'] is! bool)
      throw invalid;
    final key = (row['id'] as String, row['attempt'] as int);
    final original = remaining.remove(key);
    if (original == null ||
        row.length != original.length ||
        original.keys.any((k) => k != 'human' && row[k] != original[k]))
      throw invalid;
    votes[key] = row['human'] as bool;
  }
  return votes;
}
