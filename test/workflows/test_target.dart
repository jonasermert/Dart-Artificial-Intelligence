import 'dart:convert';
import 'dart:io';

import '../../cli/workflow.dart';
import '../check.dart' show check;

Future<void> main() async {
  final flow = Workflow.read('examples/parallel.json');
  final target = flow.select('risks');
  check(
    target.steps.single.id == 'risks' &&
        flow.select('compare').steps.length == 3,
  );
  check(
    jsonDecode(
          await workflowCommand([
            'plan',
            'examples/parallel.json',
            '--target',
            'risks',
            '--json',
          ]),
        )['steps'].length ==
        1,
  );
  try {
    flow.select('missing');
    throw StateError('Accepted unknown step');
  } on FormatException {
    check(flow.steps.length == 3);
  }
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  int calls = 0;
  server.listen((req) async {
    calls++;
    final body = jsonDecode(await utf8.decoder.bind(req).join());
    check(
      jsonDecode(body['messages'].last['content'])['task'] ==
          target.steps.single.prompt,
    );
    req.response.write('{"message":{"role":"assistant","content":"ok"}}');
    await req.response.close();
  });
  try {
    check(
      await target.run(
                origin: Uri.parse('http://127.0.0.1:${server.port}'),
                input: Stream.value([65]),
                model: 'tiny',
                json: false,
              ) ==
              'ok' &&
          calls == 1,
    );
    print('Target selection passed.');
  } finally {
    await server.close(force: true);
  }
}
