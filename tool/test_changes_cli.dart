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
      jsonDecode(data['messages'].last['content'])['task'].contains('10:00'),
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
      [...args.skip(1), 'changes', ...command],
      environment: {
        'OLLAMA_MODEL': model,
        'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}',
      },
    );
    if ((result.exitCode != 0) != fail)
      throw StateError('Unexpected exit for ${command.first}');
    return fail
        ? null
        : command.first == 'markdown'
        ? result.stdout
        : jsonDecode(result.stdout);
  }

  try {
    const old = 'examples/changes/before', name = 'guide.md';
    for (final file in [name, 'sources.json']) {
      File('examples/changes/after/$file').copySync('${dir.path}/$file');
    }
    final pair = [old, dir.path], one = [...pair, name];
    final file = File('${dir.path}/$name');
    check((await invoke(['summary', ...pair]))['modified'].single == name);
    check((await invoke(['lines', ...one])).length == 2);
    check((await invoke(['context', ...one, '1'])).length == 4);
    check((await invoke(['stats', ...pair]))['removed'] == 1);
    await invoke(['lines', ...pair, '../guide.md'], fail: true);
    final preview = await invoke(['preview', ...one]);
    final run = ['run', ...one, '--approve', preview['digest'] as String];
    await invoke(run, model: 'other', fail: true);
    check(calls == 0);
    check((await invoke(run))['output'] == 'done');
    file.writeAsStringSync('Revised');
    await invoke(run, fail: true);
    file.writeAsStringSync('person@example.invalid');
    await invoke(['preview', ...one], fail: true);
    check((await invoke(['scan', ...pair])).single['category'] == 'email');
    final report = await invoke(['markdown', ...pair]);
    check(
      report.contains('[withheld]') &&
          !report.contains('person@') &&
          calls == 1,
    );
    file.writeAsStringSync('Another document');
    File('${dir.path}/sources.json')
        .writeAsStringSync('{"schema":1,"files":["other.md"]}');
    file.renameSync('${dir.path}/other.md');
    final summary = await invoke(['summary', ...pair]);
    check(
      summary['added'].single == 'other.md' &&
          summary['removed'].single == name,
    );
    print(
      'Comparison CLI, privacy, approved request and stale review checks passed.',
    );
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
