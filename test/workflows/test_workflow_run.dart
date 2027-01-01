import 'dart:convert';
import 'dart:io';

import '../check.dart' show check;
import '../../cli/workflow.dart';

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final requests = <Map>[];
  var mode = 'ok';
  server.listen((req) async {
    check(req.uri.path == '/api/chat' && req.method == 'POST');
    final data = jsonDecode(await utf8.decoder.bind(req).join());
    check(
      data['model'] == 'tiny' &&
          data['stream'] == false &&
          !data.containsKey('tools'),
    );
    check(data['messages'].length == 2);
    requests.add(jsonDecode(data['messages'].last['content']));
    final res = req.response;
    if (mode == 'redirect') {
      res.statusCode = 307;
      res.headers.set('location', '/api/chat');
    }
    res.write(
      jsonEncode({
        'message': {
          'role': 'assistant',
          'content': switch (mode) {
            'empty' => ' ',
            'large' => 'a' * 65537,
            _ => 'private-${requests.length}',
          },
          if (mode == 'tool')
            'tool_calls': [
              {'name': 'bad'},
            ],
        },
      }),
    );
    await res.close();
  });
  try {
    final flow = Workflow.parse({
      'schema': 1,
      'steps': [
        {'id': 'a', 'prompt': 'first'},
        {'id': 'b', 'prompt': 'second'},
        {
          'id': 'c',
          'prompt': 'last',
          'needs': ['a'],
        },
      ],
    });
    Future<String> run() => flow.run(
      origin: Uri.parse('http://127.0.0.1:${server.port}'),
      model: 'tiny',
      json: true,
    );
    check(await run() == '{"step":"c","output":"private-3"}');
    check(
      requests[1]['inputs'].isEmpty &&
          jsonEncode(requests.last['inputs']) == '{"a":"private-1"}',
    );
    for (final error in ['redirect', 'empty', 'large', 'tool']) {
      mode = error;
      requests.clear();
      try {
        await run();
        throw Exception('Expected failure');
      } on StateError catch (e) {
        check(e.message.contains('at a.') && !e.message.contains('private'));
      }
      check(requests.length == 1);
    }
    final notes = Workflow.read('examples/notes.json');
    Future<String> summarize(Stream<List<int>>? input) => notes.run(
      origin: Uri.parse('http://127.0.0.1:${server.port}'),
      model: 'tiny',
      json: false,
      input: input,
    );
    requests.clear();
    mode = 'ok';
    for (final input in <Stream<List<int>>?>[
      null,
      Stream.value([255]),
      Stream.value([32]),
      Stream.fromIterable([
        List.filled(65536, 65),
        [66],
      ]),
    ]) {
      try {
        await summarize(input);
        throw StateError('Expected rejected input');
      } on FormatException {
        check(requests.isEmpty);
      }
    }
    check(
      await summarize(
            Stream.fromIterable([
              [0xc3],
              [0xa4, 10],
            ]),
          ) ==
          'private-2',
    );
    check(
      requests.first['inputs']['stdin'] == 'ä\n' &&
          !requests.last['inputs'].containsKey('stdin'),
    );
    print('Workflow isolation and failure handling passed.');
  } finally {
    await server.close(force: true);
  }
}
