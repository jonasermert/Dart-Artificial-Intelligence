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
    check(
      !data.containsKey('tools') &&
          data['model'] == 'fixture' &&
          data['stream'] == false,
    );
    check(
      jsonDecode(data['messages'].last['content'])['task'].contains('rainbows'),
    );
    request.response.write(
      jsonEncode({
        'message': {'role': 'assistant', 'content': 'done'},
      }),
    );
    await request.response.close();
  });
  Future<dynamic> invoke(
    List<String> command, {
    bool fail = false,
    String model = 'fixture',
  }) async {
    final result = await Process.run(
      args.first,
      [...args.skip(1), 'prompt', ...command],
      environment: {
        'OLLAMA_MODEL': model,
        'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}',
      },
    );
    if ((result.exitCode != 0) != fail)
      throw StateError('Unexpected exit for ${command.first}');
    return fail ? null : jsonDecode(result.stdout);
  }

  try {
    const path = 'examples/prompts/lesson.prompt.json';
    final values = File('examples/prompts/values.json')
        .copySync('${dir.path}/values.json');
    final pair = [path, values.path];
    final starter = await invoke(['init', dir.path]);
    check((await invoke(['list', starter['directory']])).length == 2);
    check((await invoke(['inspect', path]))['fields'].length == 2);
    check(
      (await invoke([
            'check',
            path,
            'examples/prompts/cases.json',
          ]))['passed'] ==
          2,
    );
    final rendered = (await invoke(['render', ...pair]))['task'];
    check(
      (await invoke(['workflow', ...pair]))['steps'].single['prompt'] ==
          rendered,
    );
    final preview = await invoke(['preview', ...pair]);
    check(preview['task'] == rendered);
    final run = ['run', ...pair, '--approve', preview['digest'] as String];
    await invoke(run, model: 'other', fail: true);
    check(calls == 0);
    check((await invoke(run))['output'] == 'done');
    values.writeAsStringSync('{"topic":"plants","audience":"students"}');
    await invoke(run, fail: true);
    check(calls == 1);
    print('Prompt CLI, model binding and stale review checks passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
