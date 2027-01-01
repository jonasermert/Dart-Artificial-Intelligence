import 'dart:convert';
import 'dart:io';

import '../test/check.dart' show check;

Future<void> main(List<String> args) async {
  final dir = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  server.listen((request) async {
    calls++;
    final data = jsonDecode(await utf8.decoder.bind(request).join());
    check(!data.containsKey('tools') && data['model'] == 'fixture');
    if (calls == 1) {
      request.response.statusCode = 503;
    } else {
      request.response.write(
        jsonEncode({
          'message': {'role': 'assistant', 'content': 'complete'},
        }),
      );
    }
    await request.response.close();
  });
  Future<String> invoke(
    List<String> command, {
    bool fail = false,
    String model = 'fixture',
  }) async {
    final r = await Process.run(
      args.first,
      [...args.skip(1), 'prompt', 'batch', ...command],
      environment: {
        'OLLAMA_MODEL': model,
        'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}',
      },
    );
    if ((r.exitCode != 0) != fail)
      throw StateError('Unexpected CLI result for ${command.first}');
    return r.stdout;
  }

  try {
    const path = 'examples/prompts/lesson.prompt.json';
    const file = 'examples/prompts/batch.json';
    const pair = [path, file];
    const cap = ['--max-requests', '2'];
    check(jsonDecode(await invoke(['inspect', ...pair]))['requests'] == 2);
    check(
      jsonDecode(await invoke(['select', ...pair, 'motion']))['rows'].length ==
          1,
    );
    check(jsonDecode(await invoke(['duplicates', ...pair])).isEmpty);
    check(
      jsonDecode(await invoke(['compare', path, ...pair]))['changes'].isEmpty,
    );
    await invoke(['preview', ...pair, '--max-requests', '1'], fail: true);
    final preview = jsonDecode(await invoke(['preview', ...pair, ...cap]));
    final run = [
      'run',
      ...pair,
      ...cap,
      '--approve',
      preview['digest'] as String,
    ];
    await invoke(run, model: 'other', fail: true);
    check(calls == 0);
    final result = await invoke(run, fail: true);
    check(calls == 2 && jsonDecode(result)['failed'] == 1);
    final report = File('${dir.path}/report.json')..writeAsStringSync(result);
    final retry = await invoke(['retry', ...pair, report.path]);
    check(jsonDecode(retry)['rows'].single['id'] == 'light');
    check(
      (await invoke(['markdown', ...pair, report.path]))
          .contains('    complete'),
    );
    check(calls == 2);
    print(
      'Batch CLI preflight, approval, failure recovery and reporting passed.',
    );
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
