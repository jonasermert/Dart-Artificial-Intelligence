import 'dart:convert';

typedef CachedFile = ({String hash, String payload});
typedef Snapshot = ({
  Map<String, CachedFile> rows,
  Map<String, dynamic> records,
  int updated,
});

/// Build a complete replacement before taking the database write lock.
/// No input map is mutated, even when a later batch fails.
Future<Snapshot> refresh({
  required List<double> Function(Object?) unitVector,
  required Map<String, String> files,
  Map<String, List<Map<String, dynamic>>> outlines = const {},
  required Map<String, CachedFile> cached,
  required String Function(String) digest,
  required List<String> Function(String) dependencies,
  required Future<List<List<double>>> Function(List<String>) embed,
}) async {
  final records = <String, dynamic>{};
  final rows = <String, CachedFile>{};
  final changed = <String>[];
  final hashes = {for (final e in files.entries) e.key: digest(e.value)};
  for (final path in files.keys) {
    final old = cached[path];
    if (old != null && old.hash == hashes[path]) {
      try {
        final record = jsonDecode(old.payload);
        if (record is! Map ||
            record['uris'] is! List ||
            (record['uris'] as List).any((uri) => uri is! String)) {
          throw FormatException('Invalid dependency cache');
        }
        unitVector(record['vector']);
        records[path] = record;
        rows[path] = old;
        continue;
      } on FormatException {
        // Recompute only malformed rows. Model and database errors propagate.
      }
    }
    changed.add(path);
  }
  final parts = [
    for (final path in changed)
      ..._parts(path, files[path]!, outlines[path] ?? const []),
  ];
  List<double>? sum;
  for (var i = 0; i < parts.length; i += 8) {
    final batch = parts.skip(i).take(8).toList();
    final vectors = await embed([for (final part in batch) part.input]);
    if (vectors.length != batch.length) {
      throw FormatException('Incomplete embedding batch');
    }
    for (final (j, part) in batch.indexed) {
      final v = unitVector(vectors[j]);
      sum ??= List<double>.filled(v.length, 0);
      if (v.length != sum.length) throw FormatException('Mixed chunk sizes');
      for (var k = 0; k < v.length; k++) {
        sum[k] += v[k] * part.weight;
      }
      if (!part.last) continue;
      final p = part.path;
      final record = {
        'vector': unitVector(sum),
        'uris': dependencies(files[p]!),
      };
      sum = null;
      records[p] = record;
      rows[p] = (hash: hashes[p]!, payload: jsonEncode(record));
    }
  }
  if (records.values.map((r) => unitVector(r['vector']).length).toSet().length >
      1) {
    throw FormatException('Vector size changed. Use a new model version.');
  }
  return (rows: rows, records: records, updated: changed.length);
}

typedef _Part = ({String path, String input, int weight, bool last});

/// Repeat the path for context without expanding the source disclosure limit.
Iterable<_Part> _parts(
  String path,
  String source,
  List<Map<String, dynamic>> symbols,
) sync* {
  final prefix = '$path\n';
  final budget = 1536 - utf8.encode(prefix).length;
  if (budget < 512) throw FormatException('Embedding path too long');
  final buffer = StringBuffer();
  final boundaries = {for (final s in symbols) s['start'] as int};
  var offset = 0;
  var bytes = 0, count = 0;
  for (final rune in source.runes.take(4000)) {
    final size = rune <= 127
        ? 1
        : rune <= 2047
        ? 2
        : rune <= 65535
        ? 3
        : 4;
    if (bytes + size > budget || (bytes >= 96 && boundaries.contains(offset))) {
      yield (path: path, input: '$prefix$buffer', weight: count, last: false);
      buffer.clear();
      bytes = count = 0;
    }
    buffer.writeCharCode(rune);
    offset += rune > 65535 ? 2 : 1;
    count++;
    bytes += size;
  }
  yield (
    path: path,
    input: '$prefix$buffer',
    weight: count == 0 ? 1 : count,
    last: true,
  );
}
