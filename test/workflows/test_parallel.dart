import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../cli/workflow.dart';
import '../check.dart' show check;

Future<void> main() async {
  final flow = Workflow.read('examples/parallel.json');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final barrier = Completer<void>();
  int count = 0;
  bool fail = false;
  server.listen((req) async {
    final body = jsonDecode(await utf8.decoder.bind(req).join());
    final msg = jsonDecode(body['messages'].last['content']);
    final index = ++count;
    if (!fail) {
      if (index == 1) await barrier.future.timeout(const Duration(seconds: 5));
      if (index == 2) barrier.complete();
      if (index == 3)
        check(
          msg['inputs'].length == 2 &&
              msg['inputs'].containsKey('risks') &&
              msg['inputs'].containsKey('benefits'),
        );
    } else if (index == 1) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      req.response.statusCode = 500;
    } else {
      return;
    }
    req.response.write(
      jsonEncode({
        'message': {'role': 'assistant', 'content': 'r$index'},
      }),
    );
    await req.response.close();
  });
  Future<String> run() => flow
      .run(
        origin: Uri.parse('http://127.0.0.1:${server.port}'),
        model: 'test',
        json: false,
        input: Stream.value([65]),
      )
      .timeout(const Duration(seconds: 8));
  try {
    check(await run() == 'r3' && count == 3);
    count = 0;
    fail = true;
    try {
      await run();
      throw Exception('Expected failure');
    } on StateError {
      check(count <= 2);
    }
    for (final bad in [0, 5, 1.2, null]) {
      try {
        Workflow.parse({
          'schema': 1,
          'parallelism': bad,
          'steps': [
            {'id': 'one', 'prompt': 'text'},
          ],
        });
        throw Exception('Bad limit accepted');
      } on FormatException {
        continue;
      }
    }
    print('Parallel join and sibling cancellation passed.');
  } finally {
    await server.close(force: true);
  }
}
