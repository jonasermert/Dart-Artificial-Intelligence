import 'dart:convert';
import 'dart:io';

import '../test/check.dart' show check;

Future<void> main(List<String> args) async {
  final dir = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  int calls = 0;
  server.listen((req) async {
    final data = jsonDecode(await utf8.decoder.bind(req).join());
    final input =
        jsonDecode(data['messages'].last['content'])['inputs']['stdin']
            as String;
    calls++;
    final text = data.containsKey('format')
        ? jsonEncode({
            'summary': 'private',
            'approved': input.contains('approved'),
          })
        : input;
    req.response.write(
      jsonEncode({
        'message': {'role': 'assistant', 'content': text},
      }),
    );
    await req.response.close();
  });
  Future<ProcessResult> run(List<String> command) => Process.run(
    args.first,
    [...args.skip(1), 'workflow', ...command],
    environment: {'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}'},
  );
  try {
    for (final kit in ['summary', 'decision']) {
      check((await run(['init', kit, dir.path])).exitCode == 0);
    }
    final command = ['suite', dir.path, '--max-requests'];
    check((await run([...command, '3'])).exitCode != 0 && calls == 0);
    check(
      (await run([...command, '4', '--check'])).exitCode == 0 && calls == 0,
    );
    final result = await run([...command, '4']);
    check(
      result.exitCode == 0 &&
          calls == 4 &&
          jsonDecode(result.stdout)['passed'] == 4,
    );
    check(
      !result.stdout.contains('private') && !result.stdout.contains('Friday'),
    );
    final flow = File('${dir.listSync().first.path}/workflow.json');
    final plan = await run(['inspect', flow.path]);
    check(jsonDecode(plan.stdout)['requests'] == 1);
    final p = await Process.start(
      args.first,
      [
        ...args.skip(1),
        'workflow',
        'run',
        'examples/parallel.json',
        '--target',
        'risks',
        '--stdin',
        '--events',
        '--max-requests',
        '1',
      ],
      environment: {'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}'},
    );
    p.stdin.write('private');
    await p.stdin.close();
    final events = await p.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .toList();
    check(
      await p.exitCode == 0 &&
          calls == 5 &&
          events.length == 2 &&
          jsonDecode(events.last)['state'] == 'completed' &&
          !events.join().contains('private'),
    );
    print('Suite, budget, target and private progress passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
