import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

import '../lib/persist.dart';
import '../lib/refresh.dart';

void main() {
  if (Platform.isLinux)
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  final db = sqlite3.openInMemory();
  try {
    db.execute(createCache);
    void save(Map<String, CachedFile> rows) => persist(
      rows,
      execute: db.execute,
      paths: () => db
          .select('SELECT path FROM embeddings')
          .map((row) => row['path'] as String),
    );
    Map<String, String> hashes() => {
      for (final row in db.select('SELECT * FROM embeddings'))
        row['path'] as String: row['hash'] as String,
    };
    const old = (hash: 'old', payload: '{}');
    const fresh = (hash: 'fresh', payload: '{}');
    save({'a': old, 'b': old});
    db.execute("UPDATE embeddings SET payload='broken' WHERE path='b'");
    save({'a': old, 'b': old});
    if (db
            .select("SELECT payload FROM embeddings WHERE path='b'")
            .single['payload'] !=
        old.payload)
      throw StateError('Same-hash repair failed');
    db.execute(
      "CREATE TRIGGER stop_write BEFORE INSERT ON embeddings WHEN NEW.path = 'z' BEGIN SELECT RAISE(ABORT, 'fixture'); END",
    );
    try {
      save({'a': fresh, 'z': fresh});
      throw StateError('Expected write failure');
    } on SqliteException catch (e) {
      if (!e.toString().contains('fixture')) rethrow;
    }
    final after = hashes();
    if (after.length != 2 || after['a'] != 'old' || after['b'] != 'old')
      throw StateError('Partial write survived');
    save({'a': fresh});
    if (hashes().length != 1 || hashes()['a'] != 'fresh')
      throw StateError('Retry failed');
    save({});
    if (hashes().isNotEmpty) throw StateError('Stale rows');
    print('SQLite rollback, retry and deletion passed.');
  } finally {
    db.dispose();
  }
}
