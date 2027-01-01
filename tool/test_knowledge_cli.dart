import 'dart:convert';
import 'dart:io';

import '../test/check.dart' show check;

/// Pass the native executable or an installed command prefix such as gh dai.
Future<void> main(List<String> args) async {
  final dir = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  const question = 'When does the greenhouse open?';
  server.listen((request) async {
    final data = jsonDecode(await utf8.decoder.bind(request).join());
    final input = jsonDecode(
      jsonDecode(data['messages'].last['content'])['inputs']['stdin'],
    );
    check(input['question'] == question && !data.containsKey('tools'));
    calls++;
    request.response.write(
      jsonEncode({
        'message': {
          'role': 'assistant',
          'content': jsonEncode({
            'answer': 'At sunrise',
            'quote': 'opens at sunrise',
            'id': 1,
          }),
        },
      }),
    );
    await request.response.close();
  });
  Future<String> run(List<String> command, {bool fail = false}) async {
    final r = await Process.run(
      args.first,
      [...args.skip(1), 'kb', ...command],
      environment: {'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}'},
    );
    if ((r.exitCode != 0) != fail)
      throw StateError(
        'Unexpected CLI result for ${command.first}. ${r.stderr}',
      );
    return (r.stdout as String).trim();
  }

  try {
    final copy = await run(['export', 'examples/knowledge', dir.path]);
    check(jsonDecode(await run(['check', copy]))['valid'] == true);
    check(
      jsonDecode(
            await run(['eval', copy, 'examples/retrieval.json']),
          )['passed'] ==
          3,
    );
    check(
      jsonDecode(await run(['phrase', copy, 'GREENHOUSE opens']))
              .single['file'] ==
          'garden.md',
    );
    check(
      jsonDecode(await run(['scope', copy, 'workshop.txt', '1', 'opens']))
              .single['line'] ==
          1,
    );
    await run(['scope', copy, 'outside.txt', '1', 'opens'], fail: true);
    check(
      jsonDecode(await run(['context', copy, 'greenhouse']))
              .single['neighbors']
              .last['line'] ==
          4,
    );
    check(jsonDecode(await run(['extracts', copy, 'opens'])).length == 2);
    check((await run(['brief', copy, 'opens'])).contains('SHA-256'));
    check(jsonDecode(await run(['audit', copy]))['files'] == 2);
    check(
      jsonDecode(
        await run([
          'compare',
          'examples/knowledge',
          copy,
          'examples/retrieval.json',
        ]),
      )['regressions'].isEmpty,
    );
    check(calls == 0);
    final digest =
        jsonDecode(await run(['preview', copy, question]))['digest'] as String;
    await run(['ask', copy, question, '--approve', 'wrong'], fail: true);
    check(calls == 0);
    final response = await run(['ask', copy, question, '--approve', digest]);
    final answer = File('${dir.path}/answer.json')..writeAsStringSync(response);
    check(
      jsonDecode(await run(['verify', copy, answer.path]))['evidenceMatches'] ==
          true,
    );
    File('$copy/garden.md').writeAsStringSync('changed');
    await run(['verify', copy, answer.path], fail: true);
    await run(['check', copy], fail: true);
    await run(['ask', copy, question, '--approve', digest], fail: true);
    check(calls == 1);
    print('Knowledge CLI approval, citation and drift checks passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
