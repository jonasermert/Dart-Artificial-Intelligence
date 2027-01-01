import 'dart:convert';
import 'dart:io';

import '../../cli/workflow.dart';
import '../check.dart' show check;

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final origin = Uri.parse('http://127.0.0.1:${server.port}');
  final flow = Workflow.read('examples/notes.json');
  var count = 0;
  late Directory saved;
  final control = RunControl();
  server.listen((req) async {
    await req.drain();
    count++;
    if (count == 2) req.response.statusCode = 500;
    if (count == 4) control.cancel();
    req.response.write(
      jsonEncode({
        'message': {'role': 'assistant', 'content': 'answer$count'},
      }),
    );
    await req.response.close();
  });
  Future<String> run({
    bool create = false,
    String input = 'secret',
    String model = 'tiny',
    Workflow? definition,
  }) => (definition ?? flow).run(
    origin: origin,
    model: model,
    json: false,
    input: Stream.value(utf8.encode(input)),
    checkpoint: create ? dir : null,
    resume: create ? null : saved,
    onCreated: (p) => saved = Directory(p),
  );
  Future<void> reject(Future<String> operation) async {
    try {
      await operation;
    } on FormatException {
      return;
    } on StateError {
      return;
    }
    throw Exception('Expected rejection');
  }

  try {
    await reject(run(create: true));
    final file = File('${saved.path}/steps.json');
    check(count == 2 && !file.readAsStringSync().contains('secret'));
    await reject(run(input: 'changed'));
    await reject(run(model: 'other'));
    await reject(
      run(
        definition: Workflow.parse({
          'schema': 1,
          'steps': [
            {
              'id': 'extract',
              'prompt': 'changed',
              'needs': ['stdin'],
            },
          ],
        }),
      ),
    );
    check(count == 2);
    check(await run() == 'answer3' && await run() == 'answer3' && count == 3);
    file.writeAsStringSync('broken');
    await reject(run());
    await reject(
      Workflow.read('examples/brief.json')
          .run(origin: origin, model: 'tiny', json: false, control: control),
    );
    check(count == 4 && control.cancelled && control.clients.isEmpty);
    print('Resume, invalidation and cancellation passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
