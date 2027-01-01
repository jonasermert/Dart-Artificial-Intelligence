import 'refresh.dart';

const createCache =
    'CREATE TABLE IF NOT EXISTS embeddings(path TEXT PRIMARY KEY, hash TEXT NOT NULL, payload TEXT NOT NULL)';

/// Acquire the write lock only after model and parser work has succeeded.
/// Read the current paths inside the lock to account for other writers.
void persist(
  Map<String, CachedFile> rows, {
  required void Function(String, List<Object?>) execute,
  required Iterable<String> Function() paths,
}) {
  execute('BEGIN IMMEDIATE', []);
  try {
    for (final path in paths().toList()) {
      if (!rows.containsKey(path))
        execute('DELETE FROM embeddings WHERE path=?', [path]);
    }
    for (final e in rows.entries) {
      execute(
        'INSERT INTO embeddings VALUES(?,?,?) ON CONFLICT(path) DO UPDATE SET hash=excluded.hash,payload=excluded.payload WHERE embeddings.hash<>excluded.hash OR embeddings.payload<>excluded.payload',
        [e.key, e.value.hash, e.value.payload],
      );
    }
    execute('COMMIT', []);
  } catch (_) {
    execute('ROLLBACK', []);
    rethrow;
  }
}
