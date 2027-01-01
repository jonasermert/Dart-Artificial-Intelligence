import 'dart:io';
import 'dart:convert';

import '../../tool/checks/check_rag_services.dart' show probe;

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = 'http://127.0.0.1:${server.port}';
  final env = {
    'DAI_OLLAMA_URL': url,
    'DAI_RERANK_URL': url,
    'DAI_RETRIEVAL_MODEL': 'fixture',
  };
  var chat = 0, rank = 0, embed = 0;
  var invalid = false;
  var failures = 0, status = 503;
  var retryAfter = false;
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join());
    if (req.uri.path == '/api/chat') {
      chat++;
      if (chat <= failures) {
        req.response.statusCode = status;
        if (retryAfter) req.response.headers.set('retry-after', '60');
        await req.response.close();
        return;
      }
    }
    if (req.uri.path == '/rerank') rank++;
    if (req.uri.path == '/api/embed') embed++;
    final payload = switch (req.uri.path) {
      '/api/chat'
          when body['model'] == 'fixture' &&
              body['stream'] == false &&
              body['format']['required'].single == 'content' =>
        {
          'done': !invalid,
          'message': {'role': 'assistant', 'content': '{"content":"reset"}'},
        },
      '/api/embed' => {
        'embeddings': [
          [1, 0],
          if (!invalid && body['input'].length == 2) [0, 1],
        ],
      },
      '/rerank' => [
        {'index': 1, 'score': 1},
        if (!invalid) {'index': 0, 'score': 0},
      ],
      _ => throw StateError('Unexpected request'),
    };
    req.response.write(jsonEncode(payload));
    await req.response.close();
  });
  try {
    for (final service in ['embeddings', 'chat', 'reranker']) {
      invalid = false;
      await probe(service, env);
      invalid = true;
      try {
        await probe(service, env);
      } on FormatException {
        continue;
      } on StateError {
        continue;
      }
      throw StateError('Incomplete $service result accepted');
    }
    invalid = false;
    for (final (code, count, header, expected) in [
      (503, 1, false, 2),
      (429, 3, false, 3),
      (502, 1, true, 1),
      (400, 1, false, 1),
    ]) {
      chat = 0;
      status = code;
      failures = count;
      retryAfter = header;
      var passed = false;
      try {
        await probe('chat', env);
        passed = true;
      } on StateError catch (error) {
        if (error.message != 'HTTP error') rethrow;
      }
      if (chat != expected || passed != (code == 503))
        throw StateError('Unexpected retry for $code');
    }
    status = 504;
    failures = 1;
    retryAfter = false;
    chat = rank = embed = 0;
    await probe('pipeline', env);
    if (chat != 3 || rank != 2 || embed != 3)
      throw StateError('Expected exactly one follow-up search');
    print('Individual probes and chained retrieval passed loopback checks.');
  } finally {
    await server.close(force: true);
  }
}
