import '../../desktop/lib/retrieval/rag_models.dart' show unitVector;

import 'dart:convert';

import '../../tool/rag_index/lib/persist.dart';
import '../../tool/rag_index/lib/refresh.dart';
import '../../tool/rag_index/lib/system_sqlite.dart';

Future<void> main() => withDatabase(':memory:', (db) async {
  Map<String, String> hashes() => run(db, 'SELECT path,hash FROM embeddings');
  void save(Map<String, CachedFile> rows) => persist(
    rows,
    execute: (sql, args) => run(db, sql, args),
    paths: () => hashes().keys,
  );
  run(db, createCache);
  const old = (hash: 'old', payload: '{}');
  const fresh = (hash: 'fresh', payload: '{}');
  save({'a': old, 'b': old});
  run(
    db,
    "CREATE TRIGGER stop_write BEFORE INSERT ON embeddings WHEN NEW.path = 'z' BEGIN SELECT RAISE(ABORT, 'fixture'); END",
  );
  try {
    save({'a': fresh, 'z': fresh});
    throw StateError('Expected SQLite constraint failure');
  } on StateError catch (e) {
    if (e.message != 'SQLite status 19') rethrow;
  }
  final after = hashes();
  if (after.length != 2 || after['a'] != 'old' || after['b'] != 'old')
    throw StateError('Partial update survived');
  save({'a': fresh});
  if (hashes().length != 1 || hashes()['a'] != 'fresh')
    throw StateError('Retry failed');
  save({});
  if (hashes().isNotEmpty) throw StateError('Deletion failed');
  // Exercise refresh against real serialized SQLite values as well.
  final files = {"lib/quote's.dart": 'Grüße', 'b.dart': 'second'};
  var embedded = 0;
  Future<void> sync() async {
    final keys = hashes();
    final payloads = run(db, 'SELECT path,payload FROM embeddings');
    final next = await refresh(
      unitVector: unitVector,
      files: files,
      cached: {
        for (final e in keys.entries)
          e.key: (hash: e.value, payload: payloads[e.key]!),
      },
      digest: (source) => source,
      dependencies: (source) => [source],
      embed: (batch) async {
        embedded += batch.length;
        return [
          for (final _ in batch) [1.0, 0.0],
        ];
      },
    );
    save(next.rows);
  }

  await sync();
  await sync();
  if (embedded != 2) throw StateError('Warm cache was recomputed');
  for (final broken in [
    '{',
    '{"uris":[1],"vector":[1,0]}',
    '{"uris":[],"vector":[0,0]}',
  ]) {
    run(db, 'UPDATE embeddings SET payload=? WHERE path=?', [broken, 'b.dart']);
    final before = embedded;
    await sync();
    await sync();
    final restored = jsonDecode(
      run(db, 'SELECT path,payload FROM embeddings')['b.dart']!,
    );
    if (embedded != before + 1 ||
        restored['uris'].single != 'second' ||
        restored['vector'].first != 1) {
      throw StateError('Expected one durable repair');
    }
  }
  final beforeEdit = embedded;
  files.remove('b.dart');
  files["lib/quote's.dart"] = 'Änderung';
  await sync();
  final payload = run(db, 'SELECT path,payload FROM embeddings').values.single;
  if (embedded != beforeEdit + 1 ||
      jsonDecode(payload)['uris'].single != 'Änderung')
    throw StateError('Incremental refresh mismatch');
  print('System SQLite rollback, retry and deletion passed.');
});
