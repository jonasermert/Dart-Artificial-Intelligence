import 'dart:convert';
import 'dart:math';

import '../../desktop/lib/knowledge/word_triples.dart';

void check(bool ok, String context) {
  if (!ok) throw StateError(context);
}

Map<String, dynamic> group(
  List<String> names,
  List<Map<String, dynamic>> pairs,
) => overlapGroups(
  [...names.reversed, 'short'],
  {
    'files': names.length + 1,
    'minimum': 50,
    'tooShort': ['short'],
    'pairs': pairs,
  },
);

void main() {
  const names = ['a', 'b', 'c', 'd', 'e'];
  // Independent all-pairs distances for all 2^10 undirected graphs.
  for (var mask = 0; mask < 1024; mask++) {
    final distance = List.generate(
      5,
      (i) => List.generate(5, (j) => i == j ? 0 : 99),
    );
    final pairs = <Map<String, dynamic>>[];
    var bit = 1;
    for (var i = 0; i < 5; i++) {
      for (var j = i + 1; j < 5; j++) {
        if ((mask & bit) != 0) {
          distance[i][j] = distance[j][i] = 1;
          pairs.add({'left': names[i], 'right': names[j], 'percent': 50});
        }
        bit <<= 1;
      }
    }
    for (var k = 0; k < 5; k++) {
      for (var row in distance) {
        for (var j = 0; j < 5; j++) {
          row[j] = min(row[j], row[k] + distance[k][j]);
        }
      }
    }
    final result = group(names, pairs);
    final seen = <String>[...result['isolated']];
    final actual = <String, int>{};
    void record(String a, String b, int length) {
      check(!actual.containsKey(a + b), 'Duplicate pair $mask');
      actual[a + b] = length;
    }

    check(result['tooShort'].single == 'short', 'Short file $mask');
    for (final g in result['groups']) {
      final members = g['members'] as List<String>;
      seen.addAll(members);
      check(members.length >= 2, 'Singleton $mask');
      for (final edge in g['direct']) {
        check(
          edge['percent'] == 50 &&
              members.contains(edge['left']) &&
              members.contains(edge['right']),
          'Direct edge $mask',
        );
        record(edge['left'], edge['right'], 1);
      }
      for (final path in g['indirectPaths'] as List<List<String>>) {
        check(path.length >= 3 && path.every(members.contains), 'Path $mask');
        for (var n = 1; n < path.length; n++) {
          check(
            distance[names.indexOf(path[n - 1])][names.indexOf(path[n])] == 1,
            'Hop $mask',
          );
        }
        // Reconstruct independently from the distance matrix: at each step,
        // select the smallest neighbor that decreases the remaining distance.
        final expected = [path.first];
        final destination = names.indexOf(path.last);
        while (expected.last != path.last) {
          final current = names.indexOf(expected.last);
          final next = List.generate(names.length, (i) => i).firstWhere(
            (i) =>
                distance[current][i] == 1 &&
                distance[i][destination] == distance[current][destination] - 1,
          );
          expected.add(names[next]);
        }
        check(path.join() == expected.join(), 'Lexicographic route $mask');
        record(path.first, path.last, path.length - 1);
      }
      for (final a in members) {
        for (final b in members) {
          if (a.compareTo(b) < 0)
            check(actual.containsKey(a + b), 'Missing pair $mask');
        }
      }
    }
    seen.sort();
    check(seen.join() == 'abcde', 'Partition $mask');
    for (var i = 0; i < 5; i++) {
      for (var j = i + 1; j < 5; j++) {
        check(
          (actual[names[i] + names[j]] ?? 99) == distance[i][j],
          'Distance $mask',
        );
      }
    }
  }
  final chain = List.generate(64, (i) => i.toString().padLeft(2, '0'));
  final links = [
    for (var i = 1; i < 64; i++) {'left': chain[i - 1], 'right': chain[i]},
  ];
  final report = overlapGroups(chain, {
    'minimum': 1,
    'files': 64,
    'tooShort': <String>[],
    'pairs': links,
  });
  final paths = report['groups'].single['indirectPaths'] as List<List<String>>;
  check(paths.length == 1953 && paths.any((p) => p.length == 64), 'Long chain');
  // Probe the maximum-size graph with many direct edges and relatively few
  // indirect ones. The independent expectation uses the first common neighbor.
  for (final complete in [true, false]) {
    bool edge(int a, int b) {
      final left = min(a, b), right = max(a, b);
      return a != b && (complete || (left * 64 + right) % 17 != 0);
    }

    final denseLinks = [
      for (var i = 0; i < chain.length; i++)
        for (var j = i + 1; j < chain.length; j++)
          if (edge(i, j)) {'left': chain[i], 'right': chain[j]},
    ].reversed.toList();
    final expected = [
      for (var i = 0; i < chain.length; i++)
        for (var j = i + 1; j < chain.length; j++)
          if (!edge(i, j))
            [
              chain[i],
              chain[List.generate(
                chain.length,
                (k) => k,
              ).firstWhere((k) => edge(i, k) && edge(k, j))],
              chain[j],
            ],
    ];
    final dense = overlapGroups(chain.reversed, {
      'minimum': 50,
      'files': chain.length,
      'tooShort': <String>[],
      'pairs': denseLinks,
    })['groups'].single;
    check(jsonEncode(dense['members']) == jsonEncode(chain), 'Dense members');
    check(
      jsonEncode(dense['direct']) == jsonEncode(denseLinks),
      'Direct order',
    );
    check(
      jsonEncode(dense['indirectPaths']) == jsonEncode(expected),
      'Dense shortest paths and pair order',
    );
  }
  final diamond = group(names, [
    {'left': 'a', 'right': 'c'},
    {'left': 'c', 'right': 'd'},
    {'left': 'a', 'right': 'b'},
    {'left': 'b', 'right': 'd'},
  ]);
  check(
    jsonEncode(diamond['groups'].single['indirectPaths']) ==
        '[["a","b","d"],["b","a","c"]]',
    'Tie break',
  );
  print(
    'All 1024 graphs, 64-file chain and dense groups, and tied paths passed.',
  );
}
