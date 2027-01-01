import 'retrieval_history.dart';

import 'dart:math' as math;

import '../../desktop/lib/retrieval/code_rag.dart' show RetrievalTrace;

import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/retrieval/rag_runtime.dart';
import 'rag_chat_retry.dart';

const corpus = {
  'archive': 'desktop/lib/core/archive.dart',
  'autonomous': 'desktop/lib/delivery/autonomous.dart',
  'code_rag': 'desktop/lib/retrieval/code_rag.dart',
  'core': 'desktop/lib/core/core.dart',
  'delivery': 'desktop/lib/delivery/delivery.dart',
  'discovery': 'desktop/lib/delivery/discovery.dart',
  'edits': 'desktop/lib/core/edits.dart',
  'extensions': 'desktop/lib/core/extensions.dart',
  'feature_worker': 'desktop/lib/delivery/feature_worker.dart',
  'providers': 'desktop/lib/core/providers.dart',
  'rag_models': 'desktop/lib/retrieval/rag_models.dart',
  'rag_runtime': 'desktop/lib/retrieval/rag_runtime.dart',
  'storage': 'desktop/lib/core/storage.dart',
  'delivery_engine': 'cli/delivery/delivery_engine.dart',
  'worker_runtime': 'cli/delivery/worker_runtime.dart',
  'workflow': 'desktop/lib/workflows/workflow.dart',
};

// Labels stay outside both the model input and the index.
const tasks = <String, List<String>>{
  'Reject Ollama endpoint URLs containing credentials before sending requests.':
      ['providers'],
  'Allow discovery to include additional tracked Dart inventory paths.': [
    'discovery',
  ],
  'Prevent queue transitions after an issue has already been approved.': [
    'delivery',
  ],
  'Add a busy timeout when opening the SQLite store for sessions.': ['storage'],
  'Reject duplicate candidate indices in the reranker response.': [
    'rag_models',
  ],
  'Increase graph traversal depth for dependency retrieval.': ['code_rag'],
  'Preserve workflow checkpoint state on resume after a failed step.': [
    'workflow',
  ],
  'Limit docker execution time and handle sandbox failures.': [
    'delivery_engine',
  ],
  'Add a new discovery flag and pass it through the worker to discovery.': [
    'discovery',
    'delivery_engine',
  ],
  'Change embedding request validation and surface indexer failures to callers.':
      ['rag_models', 'rag_runtime'],
};

String git(List<String> args) {
  final r = Process.runSync('git', args);
  if (r.exitCode != 0) throw StateError('Cannot read Git snapshot');
  return r.stdout as String;
}

const validationTasks = <String, List<String>>{
  'Validate complete user and assistant turns while importing a session archive.':
      ['archive'],
  'Preserve the UTF-8 BOM in a file snapshot before undo.': ['edits'],
  'Drain stderr and stdout in parallel when running an external command.': [
    'extensions',
  ],
  'Validate new package removals and disallow conflicting rename destinations.':
      ['discovery'],
  'Detect a regression marker missing from the red test output.': [
    'delivery_engine',
  ],
};
Future<void> main(List<String> args) => evaluateRepository(args);

Future<void> evaluateRepository(List<String> args, {AskWorker? live}) async {
  String? baseline;
  if (args.length >= 2 && args[args.length - 2] == '--baseline') {
    baseline = args.last;
    args = args.sublist(0, args.length - 2);
  }
  if (args.toSet().length != args.length ||
      args.any((a) => !['--holdout', '--adaptive'].contains(a)))
    throw FormatException(
      'Expected [--holdout] [--adaptive] [--baseline FILE]',
    );
  final hold = args.contains('--holdout');
  final adaptive = args.contains('--adaptive');
  final cases = hold ? validationTasks : tasks;
  final sha = git(['rev-parse', '--verify', 'HEAD']).trim();
  final files = <String, String>{};
  for (final path in corpus.values) {
    final entry = git(['ls-tree', sha, '--', path]);
    if (!entry.startsWith('100644 blob '))
      throw StateError('Missing regular file $path');
    files[path] = git(['show', '$sha:$path']);
  }
  final watch = Stopwatch()..start();
  if (live != null &&
      (!Platform.environment.containsKey('DAI_RAG_INDEXER') ||
          !Platform.environment.containsKey('DAI_RERANK_URL'))) {
    throw StateError('Live evaluation requires the indexer and cross-encoder.');
  }
  final index = await buildCodeIndex(
    files,
    null,
    'dai-evaluation',
    settings: live == null ? {} : null,
  );
  final setup = watch.elapsedMilliseconds;
  final results = <Packet>[];
  double recall = 0, rr = 0, ndcg = 0;
  final times = <int>[];
  var corrections = 0, rejections = 0, empty = 0, retries = 0;
  for (final e in cases.entries) {
    final expected = e.value.map((name) => corpus[name]!).toSet();
    final start = watch.elapsedMilliseconds;
    var requests = 0;
    var taskRetries = 0;
    final trace = RetrievalTrace();
    final evidence = await index.retrieve(
      {'title': e.key, 'acceptance': ''},
      (role, input) async {
        if (live == null) return {'content': ''};
        var attempts = 0;
        return retryRetrievalChat(() {
          if (attempts++ > 0) taskRetries++;
          requests++;
          return live(role, input);
        });
      },
      adaptive: adaptive,
      trace: trace,
    );
    final paths = evidence.take(3).map((row) => row['path'] as String).toList();
    final elapsed = watch.elapsedMilliseconds - start;
    times.add(elapsed);
    retries += taskRetries;
    corrections += trace.corrections;
    rejections += trace.rejected;
    if (paths.isEmpty) empty++;
    double gain(int i) => math.log(2) / math.log(i + 2);
    var dcg = 0.0, ideal = 0.0;
    for (var i = 0; i < 3; i++) {
      if (i < paths.length && expected.contains(paths[i])) dcg += gain(i);
      if (i < expected.length) ideal += gain(i);
    }
    ndcg += dcg / ideal;
    recall += paths.where(expected.contains).length / expected.length;
    final rank = paths.indexWhere(expected.contains);
    if (rank >= 0) rr += 1 / (rank + 1);
    results.add({
      'task': e.key,
      'expected': expected.toList(),
      'top3': paths,
      'missed': expected.difference(paths.toSet()).toList(),
      'agentRequests': requests,
      'chatRetries': taskRetries,
      'elapsedMs': elapsed,
      'queries': trace.queries.length,
      'corrections': trace.corrections,
      'rejected': trace.rejected,
      'stop': trace.stop,
      'ndcg@3': dcg / ideal,
    });
  }
  times.sort();
  recall /= cases.length;
  rr /= cases.length;
  final pass = recall >= .8 && rr >= .6;
  final report = <String, dynamic>{
    'suite': hold ? 'holdout' : 'development',
    'strategy': adaptive ? 'adaptive' : 'standard',
    'tasks': cases.length,
    'chatRetries': retries,
    'ndcg@3': ndcg / cases.length,
    'p95Ms': times[(times.length * .95).ceil() - 1],
    'empty': empty,
    'corrections': corrections,
    'rejected': rejections,
    'mode': live == null ? 'offline' : 'live',
    'commit': sha,
    'files': files.length,
    if (live != null) ...{
      'embeddingModel': index.models!.model,
      'retrievalModel':
          Platform.environment['DAI_RETRIEVAL_MODEL'] ??
          Platform.environment['OLLAMA_MODEL'] ??
          'qwen3:4b',
    },
    'indexMs': setup,
    'totalMs': watch.elapsedMilliseconds,
    'recall@3': recall,
    'mrr@3': rr,
    'passed': pass,
    'results': results,
  };
  if (baseline != null) {
    final file = File(baseline);
    if (file.lengthSync() > 2097152)
      throw FormatException('Baseline exceeds 2 MiB');
    final prior = jsonDecode(file.readAsStringSync());
    if (prior is! Map || prior['commit'] is! String)
      throw FormatException('Expected a repository evaluation');
    final lost = lostHits(prior, report);
    report['baselineCommit'] = prior['commit'];
    report['regressions'] = lost;
    report['passed'] = pass && lost.isEmpty;
  }
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(report));
  if (report['passed'] != true) exitCode = 1;
}
