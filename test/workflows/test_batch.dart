import 'dart:convert';
import 'dart:io';

import '../../cli/batch.dart';
import '../check.dart' show check;

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  final file = File('${dir.path}/cases');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  int count = 0;
  server.listen((req) async {
    await req.drain();
    if (++count == 1) req.response.statusCode = 500;
    req.response.write(
      jsonEncode({
        'message': {'role': 'assistant', 'content': 'answer$count'},
      }),
    );
    await req.response.close();
  });
  final logs = <String>[];
  Future<bool> run(String path) => batchCommand(
    'examples/notes.json',
    path,
    logs.add,
    origin: Uri.parse('http://127.0.0.1:${server.port}'),
  );
  try {
    final row = '{"id":"a","input":"private"}';
    for (final source in [
      '',
      '$row\n$row',
      '$row\nprivate',
      List.filled(101, row).join('\n'),
    ]) {
      file.writeAsStringSync(source);
      try {
        await run(file.path);
        throw StateError('Expected validation failure');
      } on FormatException catch (e) {
        check(!e.toString().contains('private') && count == 0);
      }
    }
    check(!await run('examples/notes.jsonl'));
    check(
      count == 3 &&
          logs.first == '{"id":"planning","ok":false}' &&
          jsonDecode(logs.last)['output'] == 'answer3',
    );
    print('Batch validation and isolated failure passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
