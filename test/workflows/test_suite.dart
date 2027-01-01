import 'dart:io';
import 'dart:convert';

import '../../cli/batch.dart';
import '../../cli/workflow.dart';
import '../check.dart' show check;

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  int calls = 0;
  server.listen((req) async {
    final data = jsonDecode(await utf8.decoder.bind(req).join());
    final input =
        jsonDecode(data['messages'].last['content'])['inputs']['stdin']
            as String;
    calls++;
    final text = data.containsKey('format')
        ? jsonEncode({
            'summary': 'private',
            'approved': input.contains('approved'),
          })
        : input;
    req.response.write(
      jsonEncode({
        'message': {'role': 'assistant', 'content': text},
      }),
    );
    await req.response.close();
  });
  Future<Map> run(int limit, {bool offline = false}) => evaluateSuite(
    dir.path,
    maxRequests: limit,
    checkOnly: offline,
    origin: Uri.parse('http://127.0.0.1:${server.port}'),
  );
  try {
    createKit('decision', dir);
    final summary = createKit('summary', dir);
    check((await run(4, offline: true))['maxRequests'] == 4 && calls == 0);
    try {
      await run(3);
      throw Exception('Budget ignored');
    } on StateError {
      check(calls == 0);
    }
    final result = await run(4);
    check(
      result['passed'] == 4 &&
          calls == 4 &&
          !jsonEncode(result).contains('private'),
    );
    File('${summary.path}/cases.jsonl').writeAsStringSync('invalid');
    try {
      await run(4);
      throw StateError('Expected preflight rejection');
    } on FormatException {
      check(calls == 4);
    }
    summary.deleteSync(recursive: true);
    Link('${dir.path}/alias').createSync(dir.path);
    try {
      await run(4);
      throw StateError('Expected link rejection');
    } on FormatException {
      check(calls == 4);
    }
    print('Suite preflight, budget and results passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
