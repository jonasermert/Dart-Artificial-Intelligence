import 'dart:convert';

import '../../desktop/lib/knowledge/word_triples.dart';

void check(bool ok, String context) {
  if (!ok) throw StateError(context);
}

const names = ['a.md', 'a1.md', 'b.txt', 'z.rst'];
final keys = [
  for (final (i, left) in names.indexed)
    for (final right in names.skip(i + 1)) (left, right),
];

Map<String, dynamic> report(int mask, {required bool later}) {
  final pairs = [
    for (final (i, key) in keys.indexed)
      if ((mask & (1 << i)) != 0)
        {
          'left': key.$1,
          'right': key.$2,
          'shared': later ? 2 : 1,
          'union': 2,
          'percent': later ? 100 : 50,
          'identicalBytes': later,
        },
  ];
  return {
    'minimum': 50,
    'files': 4,
    'tooShort': <String>[],
    'pairs': later ? pairs.reversed.toList() : pairs,
  };
}

void main() {
  // All pairs of simple undirected graphs on four filenames.
  for (var a = 0; a < 64; a++) {
    for (var b = 0; b < 64; b++) {
      final previous = report(a, later: false);
      final current = report(b, later: true);
      final diff = overlapChanges(previous, current);
      final expected = {'new': b & ~a, 'persistent': a & b, 'resolved': a & ~b};
      for (final entry in expected.entries) {
        final rows = diff[entry.key] as List;
        var index = 0;
        for (final (i, key) in keys.indexed) {
          if ((entry.value & (1 << i)) == 0) continue;
          final row = rows[index++];
          check(row['left'] == key.$1 && row['right'] == key.$2, 'Pair order');
          final old = row['before'], now = row['after'];
          check(
            entry.key == 'new'
                ? old == null
                : old['percent'] == 50 &&
                      old['shared'] == 1 &&
                      old['union'] == 2 &&
                      !old['identicalBytes'],
            'Previous score',
          );
          check(
            entry.key == 'resolved'
                ? now == null
                : now['percent'] == 100 &&
                      now['shared'] == 2 &&
                      now['union'] == 2 &&
                      now['identicalBytes'],
            'Current score',
          );
        }
        check(index == rows.length, 'Unexpected pair');
      }
    }
  }
  final before = report(63, later: false);
  final snapshot = jsonEncode(before);
  final result = overlapChanges(before, before);
  check(
    result['persistent'].length == 6 && jsonEncode(before) == snapshot,
    'Same snapshot',
  );
  try {
    overlapChanges(before, {...before, 'minimum': 51});
    throw StateError('Mismatched thresholds accepted');
  } on FormatException {
    // Reports with different thresholds cannot be compared.
  }
  print('All 4096 overlap transitions, identity and threshold checks passed.');
}
