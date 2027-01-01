import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'queue.dart';
import 'review.dart';
import 'check_review.dart' show check;

Future<void> main() async {
  check(
    validSignature(
      "It's a Secret to Everybody",
      utf8.encode('Hello, World!'),
      'sha256=757107ea0eb2509fc211221cce984b8a37570b6d7586c22c46f4379c8b043e17',
    ),
  );
  final queue = Queue(':memory:');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((r) => receive(r, queue, 'test', {'demo/example'}));
  final client = HttpClient();
  try {
    Future<int> deliver(String repo, {bool signed = true}) async {
      final bytes = utf8.encode(
        jsonEncode({
          'installation': {'id': 7},
          'repository': {'id': 8, 'full_name': repo},
          'action': 'opened',
          'issue': {'number': 9, 'updated_at': 'v1'},
        }),
      );
      final req = await client.postUrl(
        Uri.parse('http://127.0.0.1:${server.port}/webhook'),
      );
      req.headers.set('X-GitHub-Event', 'issues');
      if (signed)
        req.headers.set(
          'X-Hub-Signature-256',
          'sha256=${Hmac(sha256, utf8.encode("test")).convert(bytes)}',
        );
      req.add(bytes);
      final response = await req.close();
      await response.drain<void>();
      return response.statusCode;
    }

    check(await deliver('demo/example', signed: false) == 401);
    check(await deliver('demo/other') == 403);
    check(await deliver('demo/example') == 202);
    check(await deliver('demo/example') == 204);
    check(
      await queue.process(
        (job) => draft(
          job,
          (_, _) async => {
            'state': 'open',
            'updated_at': 'v1',
            'title': 'Example',
          },
          model: (_) async => '{"summary":"Check steps"}',
        ),
      ),
    );
    check(
      queue.db.select('SELECT status FROM work').single['status'] == 'ready',
    );
    print('Signed webhook and triage tests passed');
  } finally {
    client.close(force: true);
    await server.close(force: true);
    queue.db.dispose();
  }
}
