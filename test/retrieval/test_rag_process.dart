import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/retrieval/rag_models.dart';
import '../../desktop/lib/retrieval/rag_runtime.dart';
import '../../tool/rag_index/lib/refresh.dart';

/// Exercise process I/O with the production refresh and HTTP clients. Only
/// dependency extraction, content hashes and the network endpoints are fixtures.
Future<void> child(String mode) async {
  final request = jsonDecode(await stdin.transform(utf8.decoder).join()) as Map;
  if (mode == 'fail') {
    exitCode = 17;
    return;
  }
  if (request['scope'] != 'fixture' || request['directory'] != 'fixture-cache')
    throw StateError('Bad request');
  final models = RagModels(
    modelOrigin(request['origin']),
    request['model'],
    null,
  );
  final snapshot = await refresh(
    unitVector: unitVector,
    files: (request['files'] as Map).cast<String, String>(),
    cached: {},
    digest: (text) => text,
    dependencies: (source) => source == 'alpha' ? ['b.dart'] : [],
    embed: models.embed,
  );
  final rows = snapshot.records;
  switch (mode) {
    case 'paths':
      rows.remove('a.dart');
    case 'uris':
      rows['b.dart'] = {
        'vector': [1, 0],
        'uris': [2],
      };
    case 'size':
      rows['a.dart'] = {
        'vector': [1],
        'uris': [],
      };
    case 'type':
      rows['a.dart'] = {
        'vector': ['bad', 0],
        'uris': [],
      };
  }
  stdout.write(jsonEncode({'records': rows}));
}

Future<void> main(List<String> args) async {
  if (args.isNotEmpty) return child(args.single);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final origin = Uri.parse('http://127.0.0.1:${server.port}');
  var reranked = false;
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join());
    if (req.uri.path == '/api/embed') {
      req.response.write(
        jsonEncode({
          'embeddings': [
            for (final s in body['input'])
              s.startsWith('b.dart') ? [0, 1] : [1, 0],
          ],
        }),
      );
    } else if (req.uri.path == '/rerank' &&
        body['texts'].length == 2 &&
        body['texts'][0].startsWith('a.dart')) {
      reranked = true;
      req.response.write('[{"index":1,"score":1},{"index":0,"score":0}]');
    } else {
      req.response.statusCode = 400;
    }
    await req.response.close();
  });
  try {
    for (final mode in ['ok', 'paths', 'uris', 'size', 'type', 'fail']) {
      final process = await Process.start(Platform.resolvedExecutable, [
        Platform.script.toFilePath(),
        mode,
      ]);
      try {
        final index = await readIndex(
          process,
          {'a.dart': 'alpha', 'b.dart': 'beta'},
          null,
          'fixture',
          'fixture-cache',
          RagModels(origin, 'fixture', origin),
        );
        if (mode != 'ok') throw Exception('Invalid response accepted: $mode');
        final hits = await index.retrieve({
          'title': 'unknown',
          'acceptance': 'concept',
        }, (_, _) async => {'content': ''});
        if (!reranked || hits.first['path'] != 'b.dart')
          throw Exception('Unexpected result');
      } on FormatException {
        if (!['paths', 'uris', 'size', 'type'].contains(mode)) rethrow;
      } on StateError catch (e) {
        if (mode != 'fail' || !e.message.contains('exit 17')) rethrow;
      }
    }
    print('Indexer process, ranking and malformed response checks passed.');
  } finally {
    await server.close(force: true);
  }
}
