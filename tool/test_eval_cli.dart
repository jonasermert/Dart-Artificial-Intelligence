import 'dart:convert';
import 'dart:io';

import '../test/check.dart' show check;

/// Accept the native executable or a command prefix such as gh dai.
Future<void> main(List<String> args) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  server.listen((req) async {
    final payload = jsonDecode(await utf8.decoder.bind(req).join());
    final input =
        jsonDecode(payload['messages'].last['content'])['inputs']['stdin']
            as String;
    calls++;
    final approved = calls > 2 || input.contains('approved');
    req.response.write(
      jsonEncode({
        'message': {
          'role': 'assistant',
          'content': jsonEncode({
            'confirmed': approved,
            'summary': 'private output',
          }),
        },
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
    const evaluation = [
      'eval',
      'examples/decision.json',
      'examples/decisions.jsonl',
    ];
    final plan = await run([...evaluation, '--check']);
    check(
      plan.exitCode == 0 &&
          calls == 0 &&
          jsonDecode(plan.stdout)['maxRequests'] == 2,
    );
    final good = await run(evaluation);
    check(good.exitCode == 0 && jsonDecode(good.stdout)['passed'] == 2);
    final mismatch = await run(evaluation);
    check(
      mismatch.exitCode == 1 && jsonDecode(mismatch.stdout)['mismatches'] == 1,
    );
    check(
      !mismatch.stdout.contains('private output') &&
          !mismatch.stdout.contains('Friday'),
    );
    final batch = await run([
      'batch',
      'examples/decision.json',
      'examples/notes.jsonl',
    ]);
    check(batch.exitCode == 0 && calls == 6);
    final lines = const LineSplitter().convert(batch.stdout);
    check(
      lines.length == 2 &&
          jsonDecode(lines.last)['output']['confirmed'] == true,
    );
    print('Evaluation and batch CLI passed.');
  } finally {
    await server.close(force: true);
  }
}
