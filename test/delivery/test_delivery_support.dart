import 'dart:io';
import 'dart:convert';

import '../../desktop/lib/delivery/delivery_support.dart';
import '../../desktop/lib/delivery/autonomous.dart';

void check(bool ok) {
  if (!ok) throw StateError('Unexpected delivery state');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('dai-replay-');
  var redirects = 0;
  final service = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = 'http://127.0.0.1:${service.port}';
  var code = 200;
  service.listen((req) async {
    if (req.uri.path != '/health') redirects++;
    check(req.method == 'GET');
    if (code == 0) return;
    req.response.statusCode = code;
    if (code == 302) req.response.headers.set('location', '$url/other');
    await req.response.close();
  });
  try {
    check(await rerankerHealth(url) == 'ready');
    code = 503;
    check(await rerankerHealth(url) == 'unavailable');
    code = 302;
    check(await rerankerHealth(url) == 'unavailable' && redirects == 0);
    check(await rerankerHealth('$url/private') == 'invalid');
    code = 0;
    check(
      await rerankerHealth(url, timeout: const Duration(milliseconds: 100)) ==
          'timeout',
    );
  } finally {
    await service.close(force: true);
  }
  check(await rerankerHealth(url) == 'unavailable');
  final file = File('${dir.path}/dummy')
    ..writeAsStringSync('not an executable');
  check(await indexerStatus(file.path) == 'not executable');
  file.deleteSync();
  check(await indexerStatus(file.path) == 'missing');
  check(await indexerStatus(Platform.resolvedExecutable) == 'ready');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((req) async {
    check(req.uri.path == '/api/tags');
    req.response.write(
      jsonEncode({
        'models': [
          {'name': 'fixture:latest'},
        ],
      }),
    );
    await req.response.close();
  });
  try {
    final report = await deliveryDoctor(
      Uri.parse('http://127.0.0.1:${server.port}'),
      'fixture',
    );
    check(report['checks']['chat'] == 'ready');
    print(jsonEncode(report));
    var count = 0;
    Future<Packet> worker(String role, Packet input) async {
      if (++count == 1) throw TransientModelError();
      return {'content': 'ok'};
    }

    DeliverySession start(bool resume) => DeliverySession(
      dir: dir,
      maxCalls: 3,
      retries: 1,
      delay: Duration.zero,
      resume: resume,
    )..bind({'sha': 'one'});
    final first = start(false).wrap(worker);
    await first('builder', {'a': 1});
    await first('reviewer', {});
    check(count == 3);
    final next = start(true).wrap(worker);
    await next('builder', {'a': 1});
    check(count == 3);
    await next('reviewer', {});
    await next('builder', {'a': 2});
    check(count == 5);
    try {
      start(true).bind({'sha': 'two'});
      throw Exception('Stale checkpoint');
    } on StateError catch (e) {
      check(e.message.contains('differs'));
    }
    var n = 0;
    final session = DeliverySession(
      maxCalls: 1,
      retries: 2,
      delay: Duration.zero,
    );
    final invalid = session.wrap((_, _) async {
      n++;
      throw FormatException();
    });
    try {
      await invalid('test', {});
    } on FormatException {
      check(n == 1);
    }
    try {
      await invalid('test', {});
      throw Exception('Budget exceeded');
    } on StateError catch (e) {
      check(e.message.contains('budget'));
    }
    check(n == 1);
    print('Delivery diagnostics, budget, retry and checkpoint checks passed.');
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
