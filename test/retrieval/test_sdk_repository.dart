import 'dart:convert';
import 'dart:io';

import '../../tool/retrieval/evaluate_repository.dart' show corpus, tasks, validationTasks;

/// Exercise the native protocol on both pinned suites. Fixed model responses
/// verify transport and warm reuse, not semantic quality.
Future<void> main(List<String> args) async {
  if (args.length != 1 && !(args.length == 2 && args.last == '--worker'))
    throw ArgumentError('Expected indexer path and optional --worker');
  final worker = args.length == 2;
  final dir = Directory.systemTemp.createTempSync('dai-repo-cache-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = 'http://127.0.0.1:${server.port}';
  final documents = <String>{};
  var chunks = 0, queries = 0, rankings = 0, chats = 0;
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join());
    switch (req.uri.path) {
      case '/api/embed':
        final texts = body['input'] as List;
        final doc = texts.first.startsWith('desktop/lib/');
        if (doc) {
          chunks += texts.length;
          documents.addAll(
            texts.cast<String>().map((t) => t.split('\n').first),
          );
        } else {
          queries++;
        }
        req.response.write(
          jsonEncode({
            'embeddings': [
              for (final _ in texts) doc ? [1, 0] : [0, 1],
            ],
          }),
        );
      case '/rerank':
        rankings++;
        final texts = body['texts'] as List;
        req.response.write(
          jsonEncode([
            for (final i in texts.asMap().keys)
              {'index': i, 'score': texts.length - i},
          ]),
        );
      case '/api/chat':
        chats++;
        if (chats == 1) {
          req.response.statusCode = 503;
          break;
        }
        req.response.write(
          jsonEncode({
            'done': true,
            'message': {'role': 'assistant', 'content': '{"content":""}'},
          }),
        );
      default:
        req.response.statusCode = 404;
    }
    await req.response.close();
  });
  try {
    for (final hold in [false, true]) {
      final count = hold ? validationTasks.length : tasks.length;
      queries = rankings = chats = chunks = 0;
      final result = await Process.run(
        Platform.resolvedExecutable,
        [
          worker
              ? 'tool/retrieval/evaluate_live_rag.dart'
              : 'tool/retrieval/evaluate_live_sdk.dart',
          if (hold) '--holdout',
        ],
        environment: {
          'NO_PROXY': '127.0.0.1,localhost',
          'no_proxy': '127.0.0.1,localhost',
          'DAI_OLLAMA_URL': url,
          'DAI_RERANK_URL': url,
          'DAI_RAG_CACHE': dir.path,
          'DAI_RAG_INDEXER': File(args.first).absolute.path,
          'DAI_RETRIEVAL_MODEL': 'fixture',
          'DAI_EMBED_MODEL': 'fixture',
        },
      );
      if (result.exitCode != 0 && result.exitCode != 1)
        throw StateError('Evaluation process failed: ${result.stderr}');
      final report = jsonDecode(result.stdout);
      if (report['results'].length != count ||
          report['files'] != corpus.length ||
          documents.length != corpus.length ||
          !corpus.every(
            (name) => documents.contains('desktop/lib/$name.dart'),
          ) ||
          report['mode'] != 'live' ||
          report['suite'] != (hold ? 'holdout' : 'development') ||
          (hold ? chunks != 0 : chunks <= corpus.length) ||
          queries != count ||
          rankings != count ||
          chats != count + 1 ||
          report['chatRetries'] != 1 ||
          report['results'].first['agentRequests'] != 2 ||
          report['results'].first['chatRetries'] != 1 ||
          (report['results'] as List)
              .skip(1)
              .any(
                (row) => row['agentRequests'] != 1 || row['chatRetries'] != 0,
              ))
        throw StateError(
          'Transport counts: $documents docs, $queries queries, $rankings rankings, $chats chats',
        );
    }
    print(
      'Repository protocol passed (${worker ? 'worker' : 'SDK adapter'}). Embedded ${documents.length} files once across two processes.',
    );
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
