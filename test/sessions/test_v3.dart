import 'dart:io';
import 'dart:convert';

import '../../agent.dart';
import '../check.dart' show check;
import '../../cli/jobs.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  final home = dir.path;
  try {
    final session = Session('one', home);
    File('$home/.dai/sessions/one.json')
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode([
          {'role': 'user', 'content': 'legacy'},
          {'role': 'assistant', 'content': 'ok'},
        ]),
      );
    check(session.load().length == 2 && session.load().length == 2);
    for (int i = 0; i < 12; i++) {
      await session.save([
        {'role': 'user', 'content': 'Hallo $i'},
        {'role': 'assistant', 'content': 'gut'},
      ]);
    }
    check(session.load().length == 16 && session.search('Hallo').length == 12);
    await session.save([]);
    check(session.load().isEmpty);
    File('$home/note.md').writeAsStringSync('Zitrone ist eine Frucht');
    File('$home/.private.md').writeAsStringSync('Zitrone Geheimnis');
    final a = Agent(home, 'test', true, confirm: (_) => true)..knowledge = home;
    final hits = await a.retrieve('Zitrone');
    check(hits.contains('note.md') && !hits.contains('Geheimnis'));
    final jobs = Jobs(home);
    jobs.add('demo', 5, 'Frage', 'test');
    int runs = 0;
    Future<Json> respond(List<Json> messages) async {
      runs++;
      return {'role': 'assistant', 'content': 'ok'};
    }

    await jobs.tick(backend: respond);
    await jobs.tick(backend: respond);
    check(runs == 1);
    var streamed = '';
    a.onToken = (s) => streamed += s;
    await a.collect(
      Stream.fromIterable(['{"message":{"content":"hi"},"done":true}']),
      true,
    );
    check(streamed == 'hi');
    final result = await a.collect(
      Stream.fromIterable([
        'data: {"choices":[{"delta":{"content":"!","tool_calls":[{"index":0,"id":"x","function":{"name":"local_time","arguments":"{"}}]}}]}',
        'data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"}"}}]}}]}',
        'data: [DONE]',
      ]),
      false,
    );
    check(
      streamed == 'hi!' &&
          result['tool_calls'][0]['function']['arguments'] == '{}',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      server.listen((req) async {
        final payload = jsonDecode(await utf8.decoder.bind(req).join());
        check(payload['stream'] == true);
        req.response.writeln(
          jsonEncode({
            'message': {'content': 'Teil '},
            'done': false,
          }),
        );
        await req.response.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        req.response.writeln(
          jsonEncode({
            'message': {'content': 'zwei'},
            'done': true,
          }),
        );
        await req.response.close();
      });
      streamed = '';
      a.endpoint = Uri.parse('http://127.0.0.1:${server.port}/api/chat');
      check(await a.run('Frage') == 'Teil zwei' && streamed == 'Teil zwei');
    } finally {
      await server.close(force: true);
    }
    final plugin = Mcp(
      await Process.start(Platform.resolvedExecutable, [
        'examples/plugin.dart',
      ]),
    );
    try {
      await plugin.init();
      a.mcp = plugin;
      check(
        (await a.execute('mcp_0', {'text': 'eins zwei'})).contains('2 Wörter'),
      );
    } finally {
      plugin.close();
    }
    check(
      await a.execute('git_change', {'action': 'branch', 'value': 'denied'}) ==
          'Gesperrt.',
    );
    a.git = true;
    for (final args in [
      ['init', '-q'],
      ['config', 'user.name', 'Local Test'],
      ['config', 'user.email', 'test@example.invalid'],
      ['add', 'note.md'],
    ]) {
      check(
        (await Process.run('git', args, workingDirectory: home)).exitCode == 0,
      );
    }
    for (final change in ['branch', 'commit']) {
      final out = await a.execute('git_change', {
        'action': change,
        'value': 'sample',
      });
      check(out.startsWith('Exit 0'));
    }
    print('v3 tests passed');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
