import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/workflows/workflow.dart';
import '../../desktop/lib/delivery/delivery.dart';

Future<void> main() async {
  final temp = Directory.systemTemp.createTempSync('pocock-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final origin = Uri.parse('http://127.0.0.1:${server.port}');
  final requests = <Map>[];
  final fixture = File('examples/pocock/queue.json').readAsStringSync();
  server.listen((request) async {
    final body = jsonDecode(await utf8.decoder.bind(request).join());
    final task = jsonDecode(body['messages'].last['content']) as Map;
    requests.add(task);
    final reply = task['task'].startsWith('Convert the approved')
        ? fixture
        : 'advice';
    request.response.write(
      jsonEncode({
        'done': true,
        'message': {'role': 'assistant', 'content': reply},
      }),
    );
    await request.response.close();
  });
  void check(bool result) {
    if (!result) throw StateError('Unexpected workflow routing');
  }

  try {
    for (final name in [
      "grill-me",
      "generate-prp",
      "write-a-prd",
      "prd-to-issues",
      "tdd",
      "flutter-clean-architecture",
      "flutter-riverpod",
      "flutter-test-suite",
      "flutter-performance",
      "code-review",
      "improve-codebase-architecture",
    ]) {
      final flow = Workflow.read('examples/pocock/$name.json');
      requests.clear();
      final result = await flow.run(
        origin: origin,
        model: 'fixture',
        json: false,
        maxRequests: ['generate-prp', 'code-review'].contains(name) ? 3 : 1,
        input: Stream.value(utf8.encode('brief')),
      );
      check(
        requests.length ==
            (['generate-prp', 'code-review'].contains(name) ? 3 : 1),
      );
      check(requests.every((r) => r['inputs']['stdin'] == 'brief'));
      if (name == 'generate-prp') {
        final inputs = requests.last['inputs'];
        check(
          inputs['context'] == 'advice' && inputs['validation'] == 'advice',
        );
        check(requests.take(2).every((r) => r['inputs'].length == 1));
      }
      if (name == 'code-review') {
        final inputs = requests.last['inputs'];
        check(
          inputs['code-review'] == 'advice' && inputs['prevention'] == 'advice',
        );
        check(requests.take(2).every((r) => r['inputs'].length == 1));
      }
      if (name == 'prd-to-issues') {
        final draft = File('${temp.path}/draft.json')
          ..writeAsStringSync(result);
        final queue = File('${temp.path}/queue.json')
          ..writeAsStringSync(deliveryCommand(['init', draft.path]));
        check(
          jsonDecode(deliveryCommand(['next', queue.path]))['issue']['id'] ==
              'save',
        );
      }
    }
    print('All eleven workflows and queue handoff passed.');
  } finally {
    await server.close(force: true);
    temp.deleteSync(recursive: true);
  }
}
