import 'dart:convert';
import 'dart:io';

import '../../agent.dart';
import '../check.dart' show check;

Future<void> main(List<String> args) async {
  check(ollamaOrigin(null).port == 11434);
  check(ollamaOrigin('https://model.example.org/').scheme == 'https');
  for (final value in [
    'ftp://host',
    'http://key:secret@host',
    'http://host/api',
    'http://host?key=value',
    'http://host#fragment',
    'http://host:99999',
    'http://host:0',
    'bad',
  ]) {
    try {
      ollamaOrigin(value);
      throw StateError('Accepted malformed URL');
    } on FormatException catch (e) {
      check(!e.toString().contains('secret'));
    }
  }
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = 'http://127.0.0.1:${server.port}';
  final origin = ollamaOrigin(url);
  final home = Directory.systemTemp.createTempSync();
  int code = 200;
  int chats = 0;
  server.listen((req) async {
    final res = req.response;
    if (req.uri.path == '/api/tags') {
      check(req.method == 'GET');
      res.statusCode = code;
      if (code == 302) res.headers.set('location', '$url/api/chat');
      res.write(
        jsonEncode({
          'models': [
            {'name': 'tiny:latest'},
          ],
        }),
      );
    } else {
      check(req.uri.path == '/api/chat' && req.method == 'POST');
      final data = jsonDecode(await utf8.decoder.bind(req).join());
      check(
        data['model'] == 'tiny' && data['messages'].last['content'] == 'hello',
      );
      chats++;
      res.write(
        jsonEncode({
          'message': {'role': 'assistant', 'content': 'connected'},
        }),
      );
    }
    await res.close();
  });
  try {
    check(await checkOllama(origin, 'tiny') == 'ready');
    check(await checkOllama(origin, 'absent') == 'model_missing');
    code = 302;
    check(await checkOllama(origin, 'tiny') == 'http_302');
    code = 200;
    Future<String> run(List<String> flags) async {
      final r = await Process.run(
        args.isEmpty ? Platform.resolvedExecutable : args.first,
        [if (args.isEmpty) 'agent.dart', ...flags],
        environment: {
          'DAI_OLLAMA_URL': url,
          'OLLAMA_MODEL': 'tiny',
          'HOME': home.path,
        },
      );
      if (r.exitCode != 0) throw StateError(r.stderr);
      return (r.stdout as String).trim();
    }

    check(
      jsonDecode(await run(['doctor', '--json']))['status'] == 'ready' &&
          chats == 0,
    );
    check(await run(['hello']) == 'connected' && chats == 1);
    check(!Directory('${home.path}/.dai').existsSync());
    print('Model discovery and chat passed.');
  } finally {
    await server.close(force: true);
    home.deleteSync(recursive: true);
  }
}
