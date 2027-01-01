import 'dart:convert';
import 'dart:io';

import '../tool/fixtures/delivery_eval_fixture.dart';

Future<void> main(List<String> args) async {
  final prefix = switch (args) {
    [] => ['agent.dart', 'eval'],
    ['--sdk-only'] => ['cli/eval_command.dart'],
    _ => throw ArgumentError('Expected --sdk-only or no flags'),
  };
  var approve = true;
  final dir = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  try {
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      if (request.uri.path != '/api/chat' ||
          body.containsKey('tools') ||
          body['messages'].length != 1)
        throw StateError('Expected isolated chat');
      calls++;
      request.response.write(
        jsonEncode({
          'message': {
            'role': 'assistant',
            'content': body['model'] == 'independent'
                ? jsonEncode({'pass': approve, 'reason': 'fixture comparison'})
                : '42',
          },
        }),
      );
      await request.response.close();
    });
    final cases = File('${dir.path}/cases.json')
      ..writeAsStringSync(
        '[{"id":"answer","prompt":"Return 42","expected":"42"}]',
      );
    final process = await Process.run(
      Platform.resolvedExecutable,
      [...prefix, 'run', cases.path, '--repeat', '2', '--record'],
      environment: {
        'OLLAMA_MODEL': 'builder',
        'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}',
      },
    );
    if (process.exitCode != 0 ||
        calls != 2 ||
        jsonDecode(process.stdout)['passed'] != 2)
      throw StateError('Transport failed: ${process.stderr}');
    final recording = File('${dir.path}/recording.json')
      ..writeAsStringSync(process.stdout);
    final fixture = await evaluationFixture();
    final review = File('${dir.path}/review.json')
      ..writeAsStringSync(jsonEncode(fixture.review));
    for (final expected in [true, false]) {
      approve = expected;
      final result = await Process.run(
        Platform.resolvedExecutable,
        [...prefix, 'gate', recording.path, recording.path, review.path],
        environment: {
          'OLLAMA_MODEL': fixture.judge,
          'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}',
        },
      );
      if (result.exitCode != (expected ? 0 : 1) ||
          jsonDecode(result.stdout)['accepted'] != expected ||
          result.stdout.contains('fixture comparison') ||
          result.stdout.contains('Return 42')) {
        throw StateError('Gate did not propagate the verdict safely');
      }
    }
    if (calls != 6) throw StateError('Unexpected request count');
    print('Isolated agent transport passed');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
