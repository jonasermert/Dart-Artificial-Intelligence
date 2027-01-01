import '../../desktop/lib/core/core.dart' show Json;

import 'dart:convert';
import 'dart:io';

import '../../cli/batch.dart';
import '../check.dart' show check;

Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  server.listen((req) async {
    await req.drain();
    if (++calls == 3) req.response.statusCode = 500;
    req.response.write(
      jsonEncode({
        'message': {
          'role': 'assistant',
          'content': '{"summary":"private","confirmed":true}',
        },
      }),
    );
    await req.response.close();
  });
  Future<Json> run({bool offline = false}) => evaluateWorkflow(
    'examples/decision.json',
    'examples/decisions.jsonl',
    origin: Uri.parse('http://127.0.0.1:${server.port}'),
    checkOnly: offline,
  );
  try {
    check((await run(offline: true))['maxRequests'] == 2 && calls == 0);
    final report = await run();
    check(
      report['passed'] == 1 &&
          report['mismatches'] == 1 &&
          report['errors'] == 0,
    );
    check(
      !jsonEncode(report).contains('private') &&
          !jsonEncode(report).contains('Friday'),
    );
    check((await run())['errors'] == 1 && calls == 4);
    check(
      matchesExpectation({'contains': 'yes'}, 'yes!') &&
          !matchesExpectation({'equals': 'yes'}, 'yes!'),
    );
    try {
      validateExpectation(
        {
          'expect': {
            'fields': {'confirmed': 'true'},
          },
        },
        {'confirmed': 'boolean'},
      );
      throw StateError('Expected invalid type');
    } on FormatException {
      print('Evaluation counts, privacy and preflight passed.');
    }
  } finally {
    await server.close(force: true);
  }
}
