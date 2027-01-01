import 'dart:convert';
import 'dart:io';

import 'test_sdk_graph.dart' show graphFixture, checkGraph;

import '../../desktop/lib/retrieval/code_rag.dart';
import '../../desktop/lib/retrieval/rag_models.dart';
import '../../desktop/lib/retrieval/rag_runtime.dart';

void check(bool valid, String reason) {
  if (!valid) throw StateError(reason);
}

Future<void> main(List<String> args) async {
  await checkRetries();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final dir = Directory.systemTemp.createTempSync('index-check-');
  final origin = Uri.parse('http://127.0.0.1:${server.port}');
  var bad = false, embedded = 0;
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join());
    if (req.uri.path == '/api/embed') {
      check(
        body['model'] == 'fixture' && body['truncate'] == false,
        'embedding options',
      );
      final batch = body['input'] as List;
      embedded += batch.length;
      req.response.write(
        jsonEncode({
          'embeddings': [
            for (final s in batch)
              (s.toString().startsWith('b.dart') ||
                      s.toString().startsWith('lib/src/account.dart') ||
                      s.toString().startsWith('entry.dart'))
                  ? [0, 1]
                  : [2, 0],
          ],
        }),
      );
    } else {
      check(
        req.uri.path == '/rerank' &&
            body['texts'].length == 2 &&
            body['query'] == 'unknown concept',
        'rank payload',
      );
      req.response.write(
        jsonEncode([
          {'index': 0, 'score': 0.1},
          {'index': bad ? 0 : 1, 'score': 0.9},
        ]),
      );
    }
    await req.response.close();
  });
  try {
    final models = RagModels(origin, 'fixture', origin);
    final index = CodeIndex(
      {'a.dart': 'alpha', 'b.dart': 'beta'},
      models: models,
      vectors: {
        'a.dart': [1, 0],
        'b.dart': [0, 1],
      },
      directives: {
        'a.dart': ['b.dart'],
        'b.dart': [],
      },
    );
    Future<List> search() => index.retrieve({
      'title': 'unknown',
      'acceptance': 'concept',
    }, (_, _) async => {'content': ''});
    final hits = await search();
    check(
      hits.first['path'] == 'b.dart' && hits.last['path'] == 'a.dart',
      'graph and rerank',
    );
    bad = true;
    try {
      await search();
      throw StateError('duplicate index accepted');
    } on FormatException {
      bad = false;
    }
    for (final value in [
      [],
      [0, 0],
      [double.infinity],
    ]) {
      try {
        unitVector(value);
        throw StateError('invalid vector accepted');
      } on FormatException {
        continue;
      }
    }
    print('Embedding and cross-encoder HTTP contracts passed.');
    if (args.isEmpty) return;
    final env = {
      'DAI_RAG_INDEXER': File(args.single).absolute.path,
      'DAI_RAG_CACHE': dir.path,
      'DAI_OLLAMA_URL': origin.toString(),
      'DAI_EMBED_MODEL': 'fixture',
    };
    final files = {
      'a.dart': "/* import 'c.dart'; */\nimport 'dart:io' if (dart.library.html) 'b.dart';\nvoid alpha(){}",
      'b.dart': 'void beta(){}',
      'c.dart': 'void gamma(){}',
    };
    Future<CodeIndex> build() =>
        buildCodeIndex(files, null, 'fixture', settings: env);
    embedded = 0;
    final real = await build();
    final order = real.search(
      ['unknown'],
      semantic: {
        'unknown': [0, 1],
      },
    );
    check(order.join(',') == 'b.dart,a.dart', 'conditional AST import');
    await build();
    check(embedded == 3, 'cache missed');
    files['b.dart'] = 'void changed(){}';
    await build();
    check(embedded == 4, 'incremental update');
    files.remove('c.dart');
    await build();
    files['c.dart'] = 'void gamma(){}';
    await build();
    check(embedded == 5, 'deleted row reused');
    checkGraph(
      await buildCodeIndex(graphFixture, null, 'sdk-parity', settings: env),
    );
    final nested = await buildCodeIndex(
      {
        'lib/src/account.dart': "import 'package:fixture/session.dart';",
        'lib/session.dart': 'void renew() {}',
      },
      'fixture',
      'package-check',
      settings: env,
    );
    check(
      nested
          .search(
            ['unseen'],
            semantic: {
              'unseen': [0, 1],
            },
          )
          .contains('lib/session.dart'),
      'Missing package import',
    );
    print('SQLite and analyzer checks passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}

Future<void> checkRetries() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final origin = Uri.parse('http://127.0.0.1:${server.port}');
  final models = RagModels(origin, 'fixture', origin);
  final requests = <String>[];
  var status = 503;
  String? after;
  var recover = true;
  server.listen((req) async {
    requests.add('${req.uri} ${await utf8.decoder.bind(req).join()}');
    if (!recover || requests.length == 1) {
      req.response.statusCode = status;
      if (after != null) req.response.headers.set('retry-after', after);
    } else {
      req.response.write(
        req.uri.path == '/rerank'
            ? '[{"index":0,"score":1}]'
            : '{"embeddings":[[1,0]]}',
      );
    }
    await req.response.close();
  });
  try {
    await models.embed(['text']);
    check(requests.length == 2 && requests.toSet().length == 1, '503 replay');
    requests.clear();
    status = 429;
    after = '0';
    await models.rerank('q', {'a': 'text'});
    check(requests.length == 2 && requests.toSet().length == 1, '429 replay');
    recover = false;
    for (final (code, header, count) in [
      (400, null, 1),
      (503, '0', 3),
      (502, '0', 3),
      (504, '0', 3),
      (429, '90', 1),
      (503, 'invalid', 1),
    ]) {
      requests.clear();
      status = code;
      after = header;
      try {
        await models.embed(['text']);
        throw StateError('Expected HTTP failure');
      } on HttpException catch (error) {
        check(
          error.message == 'Model HTTP $code' && requests.length == count,
          'retry limit $code',
        );
      }
    }
  } finally {
    await server.close(force: true);
  }
}
