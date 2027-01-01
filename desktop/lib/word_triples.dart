import 'dart:collection';
import 'dart:convert';

typedef WordTriple = (int, int, int);
typedef LocatedTriple = ({WordTriple key, int line});

// Marks and Unicode join controls continue a word, but never start a token.
final _word = RegExp(
  r'[\p{L}\p{N}][\p{L}\p{N}\p{M}\u200C\u200D]*',
  unicode: true,
);

/// Exact original UTF-16 word locations, before case conversion.
Iterable<RegExpMatch> collectionWordMatches(String text) =>
    _word.allMatches(text);

/// Shared lexical token policy for local search and collection comparisons.
Iterable<String> collectionWords(String text) =>
    collectionWordMatches(text).map((match) => match[0]!.toLowerCase());

/// One scanner per comparison. Integer keys are local to this scanner.
class WordTripleScanner {
  final _ids = <String, int>{};
  int _words = 0;

  void _consumeWords(int count) {
    _words += count;
    if (_words > 250000) {
      throw FormatException('Compare at most 250000 words at a time.');
    }
  }

  Iterable<LocatedTriple> scan(String text) sync* {
    int a = -1, b = -1, firstLine = 0, secondLine = 0, line = 0;
    for (final part in const LineSplitter().convert(text)) {
      line++;
      for (final word in collectionWords(part)) {
        _consumeWords(1);
        final c = _ids.putIfAbsent(word, () => _ids.length);
        if (a >= 0) yield (key: (a, b, c), line: firstLine);
        a = b;
        b = c;
        firstLine = secondLine;
        secondLine = line;
      }
    }
  }
}

/// Select in left document order, breaking ties by the first right occurrence.
Map<String, dynamic> locateOverlap(
  Map<String, String> texts,
  String left,
  String right,
) {
  if (left == right || !texts.containsKey(left) || !texts.containsKey(right)) {
    throw FormatException('Choose two different listed files.');
  }
  final scanner = WordTripleScanner();
  final rightLines = <WordTriple, int>{};
  for (final phrase in scanner.scan(texts[right]!)) {
    rightLines[phrase.key] ??= phrase.line;
  }
  int? leftLine, rightLine;
  // Finish scanning even after a match to enforce the full pair budget.
  for (final phrase in scanner.scan(texts[left]!)) {
    if (leftLine != null) continue;
    final line = rightLines[phrase.key];
    if (line != null) {
      leftLine = phrase.line;
      rightLine = line;
    }
  }
  return {
    'found': leftLine != null,
    'leftLine': leftLine,
    'rightLine': rightLine,
  };
}

class _TripleIndex {
  _TripleIndex(this.triples);

  Set<WordTriple> triples;

  void markShared() {
    if (triples is! UnmodifiableSetView<WordTriple>) {
      triples = UnmodifiableSetView(triples);
    }
  }
}

/// Index each distinct text once, then reuse indexes with exactly equal triple
/// sets. Every manifest entry still consumes its complete word budget.
Map<String, Set<WordTriple>> indexTriples(Map<String, String> texts) {
  final scanner = WordTripleScanner();
  final byText = <String, ({_TripleIndex index, int words})>{};
  final byFingerprint = <(int, int), List<_TripleIndex>>{};
  final byName = <String, _TripleIndex>{};
  for (final entry in texts.entries) {
    final existing = byText[entry.value];
    if (existing != null) {
      scanner._consumeWords(existing.words);
      existing.index.markShared();
      byName[entry.key] = existing.index;
      continue;
    }

    final start = scanner._words;
    final triples = scanner
        .scan(entry.value)
        .map((phrase) => phrase.key)
        .toSet();
    final key = (triples.length, Object.hashAllUnordered(triples));
    final candidates = byFingerprint.putIfAbsent(key, () => []);
    _TripleIndex? match;
    // The fingerprint is only a lookup hint. Confirm equality even if the
    // fingerprint and cardinality match.
    for (final candidate in candidates) {
      if (candidate.triples.containsAll(triples)) {
        match = candidate;
        break;
      }
    }
    if (match == null) {
      match = _TripleIndex(triples);
      candidates.add(match);
    } else {
      match.markShared();
    }
    byText[entry.value] = (index: match, words: scanner._words - start);
    byName[entry.key] = match;
  }
  return {for (final entry in byName.entries) entry.key: entry.value.triples};
}

/// Return the exact intersection size when the pair can reach [required].
/// [smaller] is the set to traverse. Once too many entries have missed, even
/// matching every remaining entry cannot bring the pair up to the threshold.
int? countSharedTriples(
  Set<WordTriple> smaller,
  Set<WordTriple> larger,
  int required,
) {
  final allowedMisses = smaller.length - required;
  if (allowedMisses < 0) return null;
  if (identical(smaller, larger)) return smaller.length;
  var misses = 0;
  for (final triple in smaller) {
    if (!larger.contains(triple) && ++misses > allowedMisses) return null;
  }
  return smaller.length - misses;
}

/// Reuse intersection results within one collection comparison.
class SharedTripleCounts {
  final _counts = <(Set<WordTriple>, Set<WordTriple>, int), int?>{};

  int? count(Set<WordTriple> smaller, Set<WordTriple> larger, int required) {
    // The index builder wraps sets only when several documents share them.
    if (identical(smaller, larger) ||
        (smaller is! UnmodifiableSetView<WordTriple> &&
            larger is! UnmodifiableSetView<WordTriple>)) {
      return countSharedTriples(smaller, larger, required);
    }

    final key = (smaller, larger, required);
    if (_counts.containsKey(key)) return _counts[key];
    final shared = countSharedTriples(smaller, larger, required);
    _counts[key] = shared;
    if (smaller.length == larger.length) {
      _counts[(larger, smaller, required)] = shared;
    }
    return shared;
  }
}

/// Include a pair once if either document meets the coverage threshold.
Map<String, dynamic> phraseCoverage(Map<String, String> texts, int minimum) {
  if (minimum < 1 || minimum > 100) {
    throw FormatException('Choose a percentage from 1 to 100.');
  }
  final triples = indexTriples(texts);
  final counts = SharedTripleCounts();
  final names = texts.keys.toList()..sort();
  final pairs = <Map<String, Object>>[];
  for (final (i, left) in names.indexed) {
    final a = triples[left]!;
    if (a.isEmpty) continue;
    for (final right in names.skip(i + 1)) {
      final b = triples[right]!;
      if (b.isEmpty) continue;
      final (small, large) = a.length <= b.length ? (a, b) : (b, a);
      final required = (minimum * small.length + 99) ~/ 100;
      final shared = counts.count(small, large, required);
      if (shared == null) continue;
      pairs.add({
        'left': left,
        'right': right,
        'shared': shared,
        'leftTriples': a.length,
        'rightTriples': b.length,
        'leftPercent': shared * 100 ~/ a.length,
        'rightPercent': shared * 100 ~/ b.length,
      });
    }
  }
  return {
    'minimum': minimum,
    'files': names.length,
    'tooShort': [
      for (final n in names)
        if (triples[n]!.isEmpty) n,
    ],
    'pairs': pairs,
  };
}

/// Group the direct matches from one overlap report. The source manifest
/// bounds the graph to 64 vertices. Never infer a score for an indirect pair.
Map<String, dynamic> overlapGroups(
  Iterable<String> names,
  Map<String, dynamic> report,
) {
  final short = (report['tooShort'] as List).cast<String>();
  final eligible = names.where((name) => !short.contains(name)).toList()
    ..sort();
  final neighbors = {for (final name in eligible) name: <String>[]};
  final pairs = (report['pairs'] as List).cast<Map<String, dynamic>>();
  for (final pair in pairs) {
    final left = pair['left'] as String;
    final right = pair['right'] as String;
    neighbors[left]!.add(right);
    neighbors[right]!.add(left);
  }
  for (final adjacent in neighbors.values) {
    adjacent.sort();
  }

  // Breadth-first traversal with filename order as a stable tie breaker.
  Map<String, String> parentsFrom(String start, [Set<String>? targets]) {
    var remaining = targets?.length;
    final queue = [start];
    final parents = {start: start};
    for (var i = 0; i < queue.length; i++) {
      final current = queue[i];
      for (final next in neighbors[current]!) {
        if (parents.containsKey(next)) continue;
        parents[next] = current;
        if (targets != null && targets.contains(next)) {
          remaining = remaining! - 1;
          if (remaining == 0) return parents;
        }
        queue.add(next);
      }
    }
    return parents;
  }

  final visited = <String>{};
  final groups = <Map<String, Object>>[];
  final isolated = <String>[];
  for (final root in eligible) {
    if (visited.contains(root)) continue;
    if (neighbors[root]!.isEmpty) {
      isolated.add(root);
      continue;
    }
    final first = parentsFrom(root);
    final members = first.keys.toList()..sort();
    visited.addAll(members);
    final indirect = <List<String>>[];
    for (final (i, left) in members.indexed) {
      // Only indirect pairs need paths. Dense groups often have no such
      // destinations for a member. Retain the sorted insertion order of
      // the remaining names and search only until all are discovered.
      final targets = members.skip(i + 1).toSet()..removeAll(neighbors[left]!);
      if (targets.isEmpty) continue;
      final parents = left == root ? first : parentsFrom(left, targets);
      for (final right in targets) {
        final path = [right];
        while (path.last != left) {
          path.add(parents[path.last]!);
        }
        indirect.add(path.reversed.toList());
      }
    }
    groups.add({
      'members': members,
      'direct': pairs.where((pair) => first.containsKey(pair['left'])).toList(),
      'indirectPaths': indirect,
    });
  }
  return {
    'minimum': report['minimum'],
    'files': report['files'],
    'tooShort': short,
    'isolated': isolated,
    'groups': groups,
  };
}

/// Compare reports from SourceBook.overlap, which orders each pair by filename.
/// A missing observation means the pair did not qualify in that snapshot.
Map<String, dynamic> overlapChanges(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  if (before['minimum'] != after['minimum']) {
    throw FormatException('Compare overlap reports at the same threshold.');
  }
  Map<(String, String), Map<String, dynamic>> index(
    Map<String, dynamic> report,
  ) => {
    for (final pair in (report['pairs'] as List).cast<Map<String, dynamic>>())
      (pair['left'] as String, pair['right'] as String): {
        'shared': pair['shared'],
        'union': pair['union'],
        'percent': pair['percent'],
        'identicalBytes': pair['identicalBytes'],
      },
  };

  final old = index(before);
  final current = index(after);
  final keys = {...old.keys, ...current.keys}.toList()
    ..sort((a, b) {
      final first = a.$1.compareTo(b.$1);
      return first != 0 ? first : a.$2.compareTo(b.$2);
    });
  final added = <Map<String, dynamic>>[];
  final persistent = <Map<String, dynamic>>[];
  final resolved = <Map<String, dynamic>>[];
  for (final key in keys) {
    final prior = old[key], next = current[key];
    final bucket = prior == null
        ? added
        : next == null
        ? resolved
        : persistent;
    bucket.add({
      'left': key.$1,
      'right': key.$2,
      'before': prior,
      'after': next,
    });
  }
  return {
    'minimum': before['minimum'],
    'tooShortBefore': before['tooShort'],
    'tooShortAfter': after['tooShort'],
    'new': added,
    'persistent': persistent,
    'resolved': resolved,
  };
}

/// Render a trusted overlap report with only one-based manifest indexes.
/// Do not interpolate a filename, path, source excerpt or digest.
String overlapMarkdown(
  Iterable<String> manifestNames,
  Map<String, dynamic> report,
) {
  final indexes = {for (final (i, name) in manifestNames.indexed) name: i + 1};
  final short = [
    for (final name in (report['tooShort'] as List).cast<String>())
      indexes[name]!,
  ]..sort();
  final pairs = (report['pairs'] as List).cast<Map<String, dynamic>>();
  final minimum = report['minimum'] as int;
  final out = StringBuffer()
    ..writeln('# Document overlap')
    ..writeln()
    ..writeln('Threshold: $minimum%')
    ..writeln('Files: ${indexes.length}')
    ..writeln('Matching pairs: ${pairs.length}')
    ..writeln(
      'Files with fewer than three words: ${short.isEmpty ? "none" : short.join(", ")}',
    )
    ..writeln()
    ..writeln('File indexes start at 1 and follow the source manifest order.')
    ..writeln();
  if (pairs.isEmpty) {
    out.writeln('No matching pairs at this threshold.');
  } else {
    out
      ..writeln(
        '| File index A | File index B | Shared triples | Union | Overlap | Identical bytes |',
      )
      ..writeln('| ---: | ---: | ---: | ---: | ---: | :---: |');
    for (final pair in pairs) {
      var a = indexes[pair['left']]!, b = indexes[pair['right']]!;
      if (a > b) (a, b) = (b, a);
      final shared = pair['shared'] as int;
      final union = pair['union'] as int;
      final percent = pair['percent'] as int;
      final identical = pair['identicalBytes'] as bool;
      out.writeln(
        '| $a | $b | $shared | $union | $percent% | ${identical ? "yes" : "no"} |',
      );
    }
  }
  out
    ..writeln()
    ..writeln(
      'Counts and matching patterns can still reveal information about a collection. Review before sharing.',
    );
  return out.toString();
}

int? parseOverlapThreshold(String value) {
  final number = int.tryParse(value.trim(), radix: 10);
  return number != null && number >= 1 && number <= 100 ? number : null;
}

/// Compact desktop summary with the same threshold and scores as the CLI.
String overlapSummary(Map<String, dynamic> report) {
  final minimum = report['minimum'] as int;
  final pairs = report['pairs'] as List;
  return [
    'Document overlap · $minimum% minimum · ${pairs.length} pairs',
    for (final row in pairs.take(50))
      "${row['percent']}% · ${row['left']} ↔ ${row['right']}${row['identicalBytes'] ? ' · identical bytes' : ''}",
    if (pairs.length > 50)
      'Showing 50 pairs. Use dai kb overlap for all results.',
    'Fewer than three words: ${report['tooShort'].length}',
  ].join('\n');
}
