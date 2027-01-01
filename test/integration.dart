import 'dart:io';
import 'dart:convert';

import '../agent.dart';
import 'check.dart' show check;

Future<void> main(List<String> args) async {
  final dir = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final mcp = Mcp(
    await Process.start(Platform.resolvedExecutable, ['examples/echo.dart']),
  );
  try {
    await mcp.init().timeout(const Duration(seconds: 10));
    final a = Agent(dir.path, 'test', false, confirm: (s) => true)
      ..mcp = mcp
      ..session = Session('test', dir.path)
      ..endpoint = Uri.parse('http://127.0.0.1:${server.port}/api/chat');
    int count = 0;
    server.listen((req) async {
      final body = jsonDecode(await utf8.decoder.bind(req).join());
      final last = body['messages'].last;
      final reply = <String, dynamic>{'role': 'assistant', 'content': 'OK'};
      if (count++ == 0) {
        reply['tool_calls'] = [
          {
            'function': {
              'name': 'mcp_0',
              'arguments': {'text': 'Hallo'},
            },
          },
        ];
      } else {
        check(last['role'] == 'tool' && last['content'].contains('Hallo'));
      }
      req.response.write(jsonEncode({'message': reply}));
      await req.response.close();
    });
    check(await a.run('echo') == 'OK' && count == 2);
    check(Session('test', dir.path).load().last['content'] == 'OK');
    a.team = true;
    int calls = 0;
    await a.run(
      'plan',
      backend: (m) async {
        calls++;
        return {'role': 'assistant', 'content': 'Done'};
      },
    );
    check(calls == 3);
    a.host = 'fake';
    a.repo = 'demo/test';
    check(await a.execute('github', {'action': 'delete'}) == 'Gesperrt.');
    check(await a.execute('ssh_status', {'action': 'other'}) == 'Gesperrt.');
    if (args.contains('--mock-cli')) {
      check(
        (await a.execute('github', {
          'action': 'prs',
        })).contains('pr list -R demo/test'),
      );
      check(
        (await a.execute('ssh_status', {
          'action': 'disk',
        })).contains('fake df -h'),
      );
    }
    if (args.contains('--pdf')) {
      File('../sample.pdf').copySync('${dir.path}/test.pdf');
      check(
        (await a.execute('read_pdf', {
          'path': 'test.pdf',
          'start': '1',
        })).contains('Hallo'),
      );
    }
    print('Integration erfolgreich');
  } finally {
    await server.close(force: true);
    mcp.close();
    dir.deleteSync(recursive: true);
  }
}
