import 'dart:convert';
import 'dart:io';

/// Run from a checkout with the service probe committed.
Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = 'http://127.0.0.1:${server.port}';
  var failed = false;
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join());
    if (failed && req.uri.path == '/rerank') {
      req.response.statusCode = 400;
    } else {
      req.response.write(
        jsonEncode(switch (req.uri.path) {
          '/api/chat' => {
            'done': true,
            'message': {'role': 'assistant', 'content': '{"content":"reset"}'},
          },
          '/api/embed' => {
            'embeddings': [
              for (final _ in body['input']) [1, 0],
            ],
          },
          '/rerank' => [
            for (var i = 0; i < body['texts'].length; i++)
              {'index': i, 'score': i},
          ],
          _ => throw StateError('Unexpected endpoint'),
        }),
      );
    }
    await req.response.close();
  });
  try {
    for (final (configured, reject, expected) in [
      (true, false, 0),
      (false, false, 2),
      (true, true, 1),
    ]) {
      failed = reject;
      final env = {...Platform.environment, 'DAI_OLLAMA_URL': url}
        ..remove('DAI_RERANK_URL');
      if (configured) env['DAI_RERANK_URL'] = url;
      final r = await Process.run(
        Platform.resolvedExecutable,
        ['tool/verify_rag.dart', '--services-only'],
        environment: env,
        includeParentEnvironment: false,
      );
      final report = jsonDecode(r.stdout);
      final rows = report['results'] as List;
      final success = configured && !failed;
      if (r.exitCode != expected ||
          report['complete'] != success ||
          report['scope'] != 'services' ||
          report['indexer'] != 'none' ||
          rows.length != 6 ||
          rows.last['test'] != 'probe pipeline' ||
          rows.last['status'] != (success ? 'pass' : 'skip')) {
        throw StateError('Unexpected report: ${r.stdout} ${r.stderr}');
      }
    }
  } finally {
    await server.close(force: true);
  }
}
