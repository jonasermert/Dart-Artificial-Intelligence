import 'dart:convert';
import 'dart:io';

import '../check.dart' show check;
import '../../cli/workflow.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  bool fail = false;
  server.listen((req) async {
    await req.drain();
    if (fail) req.response.statusCode = 500;
    req.response.write(
      '{"message":{"role":"assistant","content":"private-answer"}}',
    );
    await req.response.close();
  });
  final events = <Map>[];
  Directory? saved;
  Future<String> run({bool resume = false}) =>
      Workflow.read('examples/notes.json').run(
        origin: Uri.parse('http://127.0.0.1:${server.port}'),
        input: Stream.value(utf8.encode('private-input')),
        model: 'tiny',
        json: false,
        checkpoint: resume ? null : dir,
        resume: resume ? saved : null,
        onCreated: (p) => saved = Directory(p),
        onEvent: events.add,
      );
  try {
    await run();
    await run(resume: true);
    fail = true;
    try {
      await run();
      throw Exception('Expected failure');
    } on StateError {
      check(
        events.map((e) => e['state']).join(',') ==
            'started,completed,started,completed,reused,reused,started,failed',
      );
      check(
        !jsonEncode(events).contains('private') &&
            events.every((e) => e['elapsedMs'] >= 0),
      );
    }
    print('Private lifecycle events passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
