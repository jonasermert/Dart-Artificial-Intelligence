import 'dart:convert';
import 'dart:io';

import 'evaluate_repository.dart' show tasks, validationTasks, git;

import 'retrieval_delta.dart';
export 'retrieval_delta.dart' show withinTolerance;

Future<void> main(List<String> args) async {
  if (args.length > 1 ||
      args.any((a) => !['--live-sdk', '--live-worker'].contains(a)))
    throw FormatException('Expected [--live-sdk | --live-worker]');
  final program = args.isEmpty
      ? 'evaluate_repository'
      : args.single == '--live-sdk'
      ? 'evaluate_live_sdk'
      : 'evaluate_live_rag';
  final sha = git(['rev-parse', '--verify', 'HEAD']).trim();
  final suites = <String, dynamic>{};
  var passed = true;
  for (final hold in [false, true]) {
    final suite = hold ? 'holdout' : 'development';
    final labels = hold ? validationTasks : tasks;
    Future<Map> run(bool adaptive) async {
      final r = await Process.run(Platform.resolvedExecutable, [
        'tool/retrieval/$program.dart',
        if (hold) '--holdout',
        if (adaptive) '--adaptive',
      ]);
      if (r.exitCode != 0 && r.exitCode != 1 ||
          (r.stdout as String).trim().isEmpty)
        throw StateError(
          'Evaluation unavailable for $suite (exit ${r.exitCode})',
        );
      final data = jsonDecode(r.stdout);
      if (data is! Map ||
          data['suite'] != suite ||
          data['strategy'] != (adaptive ? 'adaptive' : 'standard') ||
          data['mode'] != (args.isEmpty ? 'offline' : 'live') ||
          data['commit'] != sha ||
          data['passed'] != (r.exitCode == 0) ||
          data['results'] is! List ||
          (data['results'] as List).length != labels.length ||
          (data['results'] as List).indexed.any(
            (e) => e.$2['task'] != labels.keys.elementAt(e.$1),
          ))
        throw FormatException('Incomparable evaluation');
      return data;
    }

    final base = await run(false), candidate = await run(true);
    for (final key in ['files', 'embeddingModel', 'retrievalModel']) {
      if (base[key] != candidate[key]) throw StateError('Mismatched $key');
    }
    final changes = <Map>[];
    for (final (i, row) in (candidate['results'] as List).indexed) {
      final old = base['results'][i];
      if (row['ndcg@3'] != old['ndcg@3'])
        changes.add({
          'task': row['task'],
          'before': old['ndcg@3'],
          'after': row['ndcg@3'],
        });
    }
    final delta = retrievalDelta(base, candidate);
    final ok =
        base['passed'] == true &&
        candidate['passed'] == true &&
        passesDelta(delta);
    passed = passed && ok;
    suites[suite] = {
      'passed': ok,
      'adaptiveMinusStandard': delta,
      'changes': changes,
      'standard': base..remove('results'),
      'adaptive': candidate..remove('results'),
    };
  }
  stdout.writeln(
    const JsonEncoder.withIndent('  ')
        .convert({'passed': passed, 'commit': sha, 'suites': suites}),
  );
  if (!passed) exitCode = 1;
}
