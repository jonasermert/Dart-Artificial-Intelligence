import 'dart:convert';
import 'dart:io';

import '../../cli/workflow.dart';
import '../check.dart' show check;

Future<void> main() async {
  final flow = Workflow.read('examples/decision.json');
  final fields = flow.steps.single.output!;
  for (final bad in [
    'plain',
    '{}',
    '{"summary":1,"confirmed":false}',
    '{"summary":"ok","confirmed":true,"extra":1}',
  ]) {
    try {
      validateAnswer(bad, fields);
      throw StateError('Invalid reply accepted');
    } on FormatException {
      continue;
    }
  }
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    final data = jsonDecode(await utf8.decoder.bind(req).join());
    check(data['format']['additionalProperties'] == false);
    req.response.write(
      jsonEncode({
        'message': {
          'role': 'assistant',
          'content': '{"summary":"ok","confirmed":true}',
        },
      }),
    );
    await req.response.close();
  });
  try {
    final text = await flow.run(
      origin: Uri.parse('http://127.0.0.1:${server.port}'),
      input: Stream.value([65]),
      model: 'tiny',
      json: true,
    );
    check(jsonDecode(text)['output']['confirmed'] == true);
    print('Structured output passed.');
  } finally {
    await server.close(force: true);
  }
}
