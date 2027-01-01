import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/delivery/delivery_support.dart';
import '../../cli/delivery/worker_runtime.dart' show workerRequest;

/// Exercise the SDK-only worker transport and its retry boundary.
Future<void> main() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = Uri.parse('http://127.0.0.1:${server.port}');
  var calls = 0;
  server.listen((req) async {
    await req.drain<void>();
    calls++;
    if (calls == 2) {
      req.response.write(
        jsonEncode({
          'done': true,
          'message': {'role': 'assistant', 'content': '{"content":"ok"}'},
        }),
      );
    } else {
      req.response.statusCode = calls == 1 ? 503 : 400;
    }
    await req.response.close();
  });
  try {
    final session = DeliverySession(
      maxCalls: 5,
      retries: 2,
      delay: Duration.zero,
    );
    final ask = session.wrap((role, input) => workerRequest(role, input, url));
    final answer = await ask('retrieval', {'query': 'fixture'});
    if (answer['content'] != 'ok' || calls != 2)
      throw StateError('Expected retry');
    try {
      await ask('retrieval', {'query': 'failure'});
      throw Exception('Expected rejection');
    } on StateError {
      if (calls != 3) throw StateError('Retried permanent error');
    }
    print('Worker transient retry and permanent rejection passed.');
  } finally {
    await server.close(force: true);
  }
}
