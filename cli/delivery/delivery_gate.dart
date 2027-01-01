import 'dart:convert';
import 'dart:io';

import '../../packages/dart_evals/lib/dart_evals.dart' as evals;
import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/delivery/delivery_support.dart';
import '../../desktop/lib/chat/ollama_chat.dart';

/// Trusted host inputs. Never take policy or model selection from the worktree.
final class DeliveryEvaluation {
  final Packet baseline, review;
  final String builder, judge;
  final Future<String> Function(String model, String prompt) infer;
  DeliveryEvaluation(
    this.baseline,
    this.review,
    this.builder,
    this.judge,
    this.infer,
  );

  factory DeliveryEvaluation.environment({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    final path = env['DAI_EVAL_DIR'];
    final judge = env['DAI_JUDGE_MODEL'];
    if (path == null ||
        !Directory(path).isAbsolute ||
        judge == null ||
        judge.trim().isEmpty) {
      throw const FormatException(
        'Publication requires absolute DAI_EVAL_DIR and DAI_JUDGE_MODEL.',
      );
    }
    Packet read(String name) {
      final file = File('$path/$name.json');
      if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          file.lengthSync() > 8 * 1024 * 1024)
        throw FormatException('Expected regular $name.json up to 8 MiB');
      try {
        final data = jsonDecode(file.readAsStringSync());
        if (data is Packet) return data;
      } on FormatException {
        // Do not expose private recording excerpts in CLI errors.
      }
      throw FormatException('Invalid $name.json');
    }

    final origin = ollamaOrigin(env['DAI_OLLAMA_URL']);
    final fallback = env['OLLAMA_MODEL'] ?? 'qwen3:4b';
    String key(String name) =>
        name.trim().toLowerCase().replaceFirst(RegExp(r':latest$'), '');
    for (final role in ['BUILDER', 'REFINER', 'TESTER']) {
      if (key(judge) == key(env['DAI_${role}_MODEL'] ?? fallback)) {
        throw const FormatException(
          'Use a judge distinct from the producing models.',
        );
      }
    }
    return DeliveryEvaluation(
      read('baseline'),
      read('reviewed'),
      env['DAI_BUILDER_MODEL'] ?? fallback,
      judge,
      (model, prompt) => isolatedChat(origin, model, prompt),
    );
  }

  Packet preflight(int availableCalls) {
    final plan = _validate(availableCalls);
    final count = plan.trials.length;
    return {
      'preflightPassed': true,
      'trials': count,
      'evaluationCalls': 2 * count,
      'remainingForWorkersAndPatches': availableCalls - 2 * count,
      "agreement": plan.agreement,
    };
  }

  ({List<Packet> trials, double agreement}) _validate(int availableCalls) {
    final trials = evals.verifiedTrials(baseline, requireTiming: true);
    final policy = evals.checkCalibration(
      review,
      judge,
      builder,
      baseline['time'],
    );
    if (policy.blockers.isNotEmpty) {
      throw StateError('Evaluation blocked: ${policy.blockers}');
    }
    if (trials.any((trial) => trial.containsKey('error')) ||
        DateTime.tryParse(baseline['time']) == null) {
      throw const FormatException('Expected an error-free baseline recording.');
    }
    if (trials.length * 2 + 1 > availableCalls) {
      throw StateError('Insufficient DAI_MAX_CALLS for evaluation.');
    }
    return (trials: trials, agreement: policy.metrics["accuracy"] as double);
  }

  Future<DeliveryGate> start(DeliverySession session) async {
    final trials = _validate(session.maxCalls - session.calls).trials;
    final tasks = [
      for (final trial in trials)
        if (trial['attempt'] == 1) evals.Task.read(trial['task']),
    ];
    Future<String> call(String model, String prompt) {
      session.chargeCall();
      return infer(model, prompt);
    }

    Future<String> assess(String prompt) => call(judge, prompt);
    final current = await evals.Runner().run(
      tasks,
      (p) => call(builder, p),
      version: builder,
      record: true,
      repeat: baseline['repeat'],
    );
    late final Packet result;
    try {
      result = await evals.evaluateStages(
        baseline,
        current,
        review,
        assess,
        judge,
      );
    } on FormatException {
      throw const FormatException(
        "Invalid evaluation report or judge response.",
      );
    }
    if (result['accepted'] != true)
      throw StateError('Evaluation blocked: ${result['blockers']}');
    return DeliveryGate._(assess);
  }
}

/// Created only by a successful batch evaluation. Judge every actual patch.
final class DeliveryGate {
  final evals.Model _assess;
  DeliveryGate._(this._assess);

  Future<void> checkCandidate(
    String sha,
    Packet issue,
    Files original,
    Candidate candidate,
  ) async {
    final task = evals.Task(
      issue['id'],
      jsonEncode({
        'base': sha,
        'issue': issue,
        'original': {...original}..remove('pubspec.lock'),
      }),
      'The patch must satisfy every acceptance criterion, preserve existing behavior and tests, '
      'and cover the regression. Reject unrelated changes, unsupported APIs, '
      'unsafe operations or insufficient evidence.',
    );
    final output = jsonEncode({
      'changes': {...candidate.changes}..remove('pubspec.lock'),
      'lockfileChanged': candidate.changes.containsKey('pubspec.lock'),
      'removed': candidate.removed.toList(),
      'operations': candidate.operations,
      'redExit': candidate.redExit,
      'attempts': candidate.attempts,
    });
    late final Packet verdict;
    try {
      verdict = await evals.judgeAnswer(task, output, _assess);
    } on FormatException {
      throw const FormatException('Invalid candidate verdict.');
    }
    if (verdict['pass'] != true)
      throw StateError('Evaluation rejected the final candidate.');
  }
}
