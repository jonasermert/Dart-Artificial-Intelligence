import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'events.dart' show accept;

void check(bool value) {
  if (!value) throw StateError('Failed');
}

void main() {
  final dir = Directory.systemTemp.createTempSync();
  final key = 'x' * 40;
  try {
    for (final action in [
      'purchased',
      'changed',
      'pending_change',
      'cancelled',
      'pending_change_cancelled',
    ]) {
      final bytes = utf8.encode(
        jsonEncode({
          'action': action,
          'effective_date': '2027-01-01T00:00:00Z',
          'sender': {'login': 'discard-me'},
          'marketplace_purchase': {
            'plan': {'id': 2},
            'account': {'id': 1},
          },
        }),
      );
      final signature =
          'sha256=${Hmac(sha256, utf8.encode(key)).convert(bytes)}';
      int process(List<int> data) =>
          accept(dir, key, 'marketplace_purchase', data, signature);
      check(process([...bytes, 32]) == 401);
      check(process(bytes) == 202);
      check(process(bytes) == 204);
    }
    check(dir.listSync().length == 5);
    for (final file in dir.listSync().whereType<File>()) {
      check(!file.readAsStringSync().contains('discard-me'));
    }
    print('Marketplace event tests passed');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
