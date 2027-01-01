import 'dart:io';

import 'package:crypto/crypto.dart';

const url =
    'https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-2.9.4/sqlite3.wasm';
const hash = '922a76b182b6af69b030c8e2fdd3283ecc8e827248b20e4b1f3f3db170b52117';

Future<void> main(List<String> args) async {
  final target = File.fromUri(Platform.script.resolve('../web/sqlite3.wasm'));
  bool verified(File file, [String expected = hash]) =>
      file.existsSync() &&
      sha256.convert(file.readAsBytesSync()).toString() == expected;
  if (args.isNotEmpty) {
    if (args.single != '--verify-build')
      throw ArgumentError('Unexpected argument');
    final built = File.fromUri(
      Platform.script.resolve('../build/web/sqlite3.wasm'),
    );
    if (!verified(
      built,
      'b539c4b85442683970a7b8c570096e1c5cab4107bbb8140924bd3aacdb4e3c1c',
    ))
      throw StateError('Missing or changed release SQLite WASM');
    return;
  }
  if (verified(target)) return;
  final dir = target.parent.createTempSync('.sqlite-');
  try {
    final tmp = File('${dir.path}/sqlite3.wasm');
    final p = await Process.run('curl', [
      '--proto',
      '=https',
      '--proto-redir',
      '=https',
      '--fail',
      '--location',
      '--max-time',
      '90',
      '--output',
      tmp.path,
      url,
    ]);
    if (p.exitCode != 0 || !verified(tmp))
      throw StateError(
        'SQLite download or checksum failed. Existing asset unchanged.',
      );
    tmp.renameSync(target.path);
  } finally {
    dir.deleteSync(recursive: true);
  }
}
