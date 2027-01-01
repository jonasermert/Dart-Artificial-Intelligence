import 'publish.dart';

import 'dart:async';
import 'dart:io';

import 'queue.dart';
import 'review.dart';

Future<void> main(List<String> args) async {
  final home = Directory('${Platform.environment["HOME"]}/.dai')
    ..createSync(recursive: true);
  final queue = Queue('${home.path}/review.sqlite');
  try {
    if (args.length != 1 || args.single != 'serve')
      return await manage(queue, args);
    final secret = requiredEnv('DAI_WEBHOOK_SECRET');
    if (secret.length < 32)
      throw StateError('Use a high-entropy secret of at least 32 characters');
    final allow = requiredEnv('DAI_REPOSITORIES')
        .split(',')
        .map((v) => v.trim())
        .toSet();
    requiredEnv('DAI_APP_CLIENT_ID');
    requiredEnv('DAI_APP_KEY_FILE');
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      int.parse(Platform.environment['DAI_PORT'] ?? '8787'),
    );
    print('Webhook receiver on 127.0.0.1:${server.port}/webhook');
    server.listen((req) => unawaited(receive(req, queue, secret, allow)));
    while (true) {
      final ran = await queue.process((job) async {
        if (!allow.contains(job['repo'])) throw StateError('Not allowed');
        return draft(job, await apiFor(job));
      });
      if (!ran) await Future<void>.delayed(const Duration(seconds: 1));
    }
  } finally {
    queue.db.dispose();
  }
}
