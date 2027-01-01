import '../../desktop/lib/retrieval/rag_models.dart' show unitVector;

import 'dart:convert';

import '../../tool/rag_index/lib/refresh.dart';

void check(bool valid, String reason) {
  if (!valid) throw StateError(reason);
}

Future<void> main() async {
  final files = {for (var n = 0; n < 10; n++) '$n.dart': 'source $n'};
  final batches = <int>[];
  var parses = 0;
  Future<Snapshot> run(
    Map<String, CachedFile> previous, {
    bool mismatch = false,
    bool fail = false,
  }) => refresh(
    unitVector: unitVector,
    files: files,
    cached: previous,
    digest: (text) => text,
    dependencies: (text) {
      parses++;
      return [text];
    },
    embed: (inputs) async {
      batches.add(inputs.length);
      if (fail && inputs.length < 8) throw StateError('Interrupted');
      return [
        for (final _ in inputs) mismatch ? [1.0, 0.0, 0.0] : [1.0, 0.0],
      ];
    },
  );
  final first = await run({});
  check(
    first.updated == 10 && batches.join(',') == '8,2' && parses == 10,
    'Unexpected initial work',
  );
  final warm = await run(first.rows);
  check(
    warm.updated == 0 && batches.length == 2 && parses == 10,
    'Recomputed cached records',
  );
  files.remove('1.dart');
  files['2.dart'] = 'changed';
  final delta = await run(warm.rows);
  check(
    delta.updated == 1 &&
        batches.last == 1 &&
        parses == 11 &&
        !delta.rows.containsKey('1.dart') &&
        delta.records['2.dart']['uris'].single == 'changed',
    'Invalid update',
  );
  files['1.dart'] = 'source 1';
  final restored = await run(delta.rows);
  check(restored.updated == 1, 'Reused removed content');
  files['1.dart'] = 'changed again';
  try {
    await run(restored.rows, mismatch: true);
    throw StateError('Mixed dimensions accepted');
  } on FormatException {
    /* expected */
  }
  files.updateAll((p, s) => '$s new');
  try {
    await run(restored.rows, fail: true);
    throw StateError('Interrupted refresh accepted');
  } on StateError catch (e) {
    if (e.message != 'Interrupted') rethrow;
  }
  check(
    restored.rows['1.dart']!.hash == 'source 1' &&
        restored.rows['2.dart']!.hash == 'changed',
    'Input snapshot modified',
  );
  files.clear();
  final seen = <String>[];
  final source = '🌍' * 4000;
  Future<Snapshot> longRun(Map<String, CachedFile> cache) => refresh(
    unitVector: unitVector,
    files: {'ä.dart': '${source}private'},
    cached: cache,
    digest: (s) => s,
    dependencies: (s) => [s],
    embed: (inputs) async {
      check(inputs.length <= 8, 'Oversized batch');
      seen.addAll(inputs);
      return [
        for (final text in inputs)
          text.endsWith('🌍') && text.runes.length == 389
              ? [1.0, 0.0]
              : [0.0, 1.0],
      ];
    },
  );
  final split = await longRun({});
  final n = seen.length;
  check(
    n > 8 &&
        seen.every(
          (t) => utf8.encode(t).length <= 1536 && t.startsWith('ä.dart\n'),
        ) &&
        seen.map((t) => t.split('\n').last).join() == source,
    'Invalid source window',
  );
  final vector = split.records['ä.dart']['vector'] as List<double>;
  check(
    (vector.first / vector.last - 3820 / 180).abs() < 1e-8,
    'Incorrect weights',
  );
  check(
    (await longRun(split.rows)).updated == 0 && n == seen.length,
    'Warm cache miss',
  );
  try {
    await refresh(
      unitVector: unitVector,
      files: {'a': 'x' * 3068},
      cached: {},
      digest: (s) => s,
      dependencies: (_) => [],
      embed: (_) async => [
        [1.0],
        [-1.0],
      ],
    );
    throw StateError('Zero centroid accepted');
  } on FormatException {
    // Invalid embeddings must abort before persistence.
  }
  final empty = await run(restored.rows);
  check(empty.rows.isEmpty && empty.updated == 0, 'Empty snapshot');
  print('Incremental refresh, deletion, batching and failure checks passed.');
}
