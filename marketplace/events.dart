import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

bool verified(String secret, List<int> data, String? signature) {
  if (secret.length < 32 || signature == null || signature.length != 71)
    return false;
  final expected = 'sha256=${Hmac(sha256, utf8.encode(secret)).convert(data)}';
  var diff = 0;
  for (var i = 0; i < 71; i++) {
    diff |= signature.codeUnitAt(i) ^ expected.codeUnitAt(i);
  }
  return diff == 0;
}

int accept(
  Directory inbox,
  String secret,
  String event,
  List<int> raw,
  String? signature,
) {
  if (!verified(secret, raw, signature)) return 401;
  if (event == 'ping') return 200;
  if (event != 'marketplace_purchase') return 204;
  final data = jsonDecode(utf8.decode(raw));
  final action = data['action'];
  if (![
    'purchased',
    'changed',
    'cancelled',
    'pending_change',
    'pending_change_cancelled',
  ].contains(action))
    return 400;
  final purchase = data['marketplace_purchase'];
  final date = DateTime.parse(data['effective_date']).toUtc();
  final record = {
    'action': action,
    'effective': date.toIso8601String(),
    'account': purchase['account']['id'] as int,
    'plan': purchase['plan']['id'] as int,
  };
  final hash = sha256.convert(raw);
  final target = File('${inbox.path}/$hash.json');
  if (target.existsSync()) return 204;
  final tmp = inbox.createTempSync('incoming-');
  try {
    File('${tmp.path}/event')
        .writeAsStringSync(jsonEncode(record), flush: true);
    File('${tmp.path}/event').renameSync(target.path);
  } finally {
    tmp.deleteSync(recursive: true);
  }
  stdout.writeln('Marketplace $action · $date · $hash');
  return 202;
}

Future<void> main() async {
  final secret = Platform.environment['DAI_MARKETPLACE_SECRET'] ?? '';
  if (secret.length < 32)
    throw StateError('Set a dedicated high-entropy DAI_MARKETPLACE_SECRET');
  final inbox = Directory('${Platform.environment["HOME"]}/.dai/marketplace')
    ..createSync(recursive: true);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 8788);
  server.listen((req) async {
    try {
      if (req.method != 'POST' || req.uri.path != '/marketplace') {
        req.response.statusCode = 404;
        return;
      }
      final raw = <int>[];
      await for (final block in req.timeout(const Duration(seconds: 8))) {
        if (raw.length + block.length > 512000) {
          req.response.statusCode = 413;
          return;
        }
        raw.addAll(block);
      }
      req.response.statusCode = accept(
        inbox,
        secret,
        req.headers.value('X-GitHub-Event') ?? '',
        raw,
        req.headers.value('X-Hub-Signature-256'),
      );
    } on FileSystemException {
      req.response.statusCode = 503;
    } catch (_) {
      req.response.statusCode = 400;
    } finally {
      await req.response.close();
    }
  });
}
