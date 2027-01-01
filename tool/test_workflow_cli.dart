import 'dart:convert';
import 'dart:io';

import '../test/check.dart' show check;

Future<void> main(List<String> args) async {
  if (args.isEmpty)
    throw ArgumentError(
      'Pass a CLI executable, optionally followed by prefix arguments.',
    );
  final home = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  server.listen((req) async {
    final payload = jsonDecode(await utf8.decoder.bind(req).join());
    final inputs = jsonDecode(payload['messages'].last['content'])['inputs'];
    check(
      jsonEncode(inputs) ==
          (calls == 0 ? '{"stdin":"café"}' : '{"extract":"first"}'),
    );
    req.response.write(
      jsonEncode({
        'message': {
          'role': 'assistant',
          'content': ++calls == 1 ? 'first' : 'done',
        },
      }),
    );
    await req.response.close();
  });
  Future<String> run(List<String> command, {bool fail = false}) async {
    final p = await Process.start(
      args.first,
      [...args.skip(1), 'workflow', ...command],
      environment: {
        'HOME': home.path,
        'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}',
      },
    );
    final output = p.stdout.transform(utf8.decoder).join();
    final errors = p.stderr.transform(utf8.decoder).join();
    if (command.contains('--stdin')) p.stdin.add(utf8.encode('café'));
    await p.stdin.close();
    if ((await p.exitCode != 0) != fail) throw StateError(await errors);
    return (await output).trim();
  }

  try {
    const path = 'examples/notes.json';
    check((await run(['plan', path, '--json'])).contains('"needs":["stdin"]'));
    await run(['run', path], fail: true);
    await run(['run', path, '--json', '--json'], fail: true);
    check(calls == 0);
    check(
      await run(['run', path, '--stdin', '--json']) ==
          '{"step":"summary","output":"done"}',
    );
    check(calls == 2 && !Directory('${home.path}/.dai').existsSync());
    print('Workflow CLI and UTF-8 pipe passed.');
  } finally {
    await server.close(force: true);
    home.deleteSync(recursive: true);
  }
}
