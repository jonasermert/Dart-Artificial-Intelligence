import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../desktop/lib/knowledge/word_triples.dart';

/// Isolate grouping cost from reading and indexing the collection.
void main(List<String> args) {
  final iterations = args.isEmpty ? 100 : int.tryParse(args.single);
  if (iterations == null || iterations < 1) {
    throw ArgumentError('Pass a positive iteration count.');
  }
  final names = List.generate(64, (i) => 'note${i.toString().padLeft(2, '0')}');
  for (final fixture in ['clique', 'near-clique', 'chain', 'two-cliques']) {
    final pairs = <Map<String, dynamic>>[];
    for (var i = 0; i < names.length; i++) {
      for (var j = i + 1; j < names.length; j++) {
        final adjacent = switch (fixture) {
          'clique' => true,
          'near-clique' => (i * 64 + j) % 17 != 0,
          'chain' => j == i + 1,
          _ => i ~/ 32 == j ~/ 32,
        };
        if (adjacent) {
          pairs.add({'left': names[i], 'right': names[j], 'percent': 80});
        }
      }
    }
    final report = {
      'minimum': 50,
      'files': names.length,
      'tooShort': <String>[],
      'pairs': pairs,
    };
    final reference = overlapGroups(names, report);
    final digest = sha256.convert(utf8.encode(jsonEncode(reference)));
    final times = <int>[];
    var observed = 0;
    for (var trial = 0; trial < 5; trial++) {
      final watch = Stopwatch()..start();
      for (var i = 0; i < iterations; i++) {
        final result = overlapGroups(names, report);
        observed += (result['groups'] as List).length;
      }
      watch.stop();
      times.add(watch.elapsedMicroseconds);
    }
    final groupCount = (reference['groups'] as List).length;
    if (observed != groupCount * iterations * times.length) {
      throw StateError('Inconsistent group count.');
    }
    times.sort();
    stdout.writeln(
      '$fixture edges=${pairs.length} '
      'groups=$groupCount median_us=${(times[2] / iterations).round()} '
      'sha256=$digest',
    );
  }
}
