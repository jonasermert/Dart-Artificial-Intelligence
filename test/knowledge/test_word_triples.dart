import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../desktop/lib/knowledge/word_triples.dart';

void expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

void rejects(void Function() call) {
  try {
    call();
  } on FormatException {
    return;
  }
  throw StateError('Expected invalid input.');
}

class TrackedTripleSet extends UnmodifiableSetView<WordTriple> {
  TrackedTripleSet(super.source);

  int lookups = 0;

  @override
  bool contains(Object? element) {
    lookups++;
    return super.contains(element);
  }
}

void main() {
  const sources = {
    'first.md': '\r\nÜBER\rden\nSee.\nOne two three',
    'second.md': 'one TWO three\r\n\r\nüber, den see!\nüber den see',
    'empty.md': '',
    'short.md': 'one two',
    'other.md': 'one two nine',
  };
  final hit = locateOverlap(sources, 'first.md', 'second.md');
  expect(
    jsonEncode(hit) == '{"found":true,"leftLine":2,"rightLine":3}',
    'First left match, earliest right line, no text',
  );
  final reverse = locateOverlap(sources, 'second.md', 'first.md');
  expect(
    reverse['leftLine'] == 1 && reverse['rightLine'] == 5,
    'Reversing the pair changes priority',
  );
  for (final name in ['short.md', 'empty.md', 'other.md']) {
    final miss = locateOverlap(sources, 'first.md', name);
    expect(
      jsonEncode(miss) == '{"found":false,"leftLine":null,"rightLine":null}',
      'No shared phrase',
    );
  }
  rejects(() => locateOverlap(sources, 'first.md', 'first.md'));
  rejects(() => locateOverlap(sources, 'first.md', '../unknown.md'));

  final sample = {
    for (final name in ['original.md', 'revised.md'])
      name: File('examples/overlap/$name').readAsStringSync(),
  };
  final example = locateOverlap(sample, 'original.md', 'revised.md');
  expect(example['leftLine'] == 1 && example['rightLine'] == 1, 'Example');

  // Cross-check the rolling window against a direct scan with one word per line.
  final random = Random(132);
  for (int n = 0; n < 200; n++) {
    List<int> words() =>
        List.generate(random.nextInt(25), (_) => random.nextInt(5));
    final left = words(), right = words();
    int? l, r;
    outer:
    for (int i = 0; i + 2 < left.length; i++) {
      for (int j = 0; j + 2 < right.length; j++) {
        if (left[i] == right[j] &&
            left[i + 1] == right[j + 1] &&
            left[i + 2] == right[j + 2]) {
          l = i + 1;
          r = j + 1;
          break outer;
        }
      }
    }
    final result = locateOverlap(
      {'a': left.join('\n'), 'b': right.join('\r\n')},
      'a',
      'b',
    );
    expect(
      result['found'] == (l != null) &&
          result['leftLine'] == l &&
          result['rightLine'] == r,
      'Reference case $n',
    );
  }
  final full = {'a': 'a ' * 125000, 'b': 'a ' * 125000};
  expect(locateOverlap(full, 'a', 'b')['found'], 'Exact word limit');
  rejects(() => locateOverlap({...full, 'a': 'a ' * 125001}, 'a', 'b'));
  rejects(() => phraseCoverage(full, 0));
  rejects(() => phraseCoverage(full, 101));
  rejects(() => phraseCoverage({...full, 'c': 'one'}, 1));
  expect(
    phraseCoverage(full, 100)['pairs'].single['shared'] == 1,
    'Repeated words',
  );
  final embedded = phraseCoverage({
    'z': 'ÜBER den See',
    'a': 'before über den see after',
    'b': 'one two',
  }, 100);
  final pair = embedded['pairs'].single;
  expect(
    embedded['tooShort'].single == 'b' &&
        pair['left'] == 'a' &&
        pair['leftPercent'] == 33 &&
        pair['rightPercent'] == 100 &&
        !jsonEncode(embedded).contains('before'),
    'Containment and privacy',
  );
  const partial = {'a': 'a b c d e', 'b': 'a b c d f'};
  expect(
    phraseCoverage(partial, 66)['pairs'].length == 1 &&
        phraseCoverage(partial, 67)['pairs'].isEmpty,
    'Threshold boundary',
  );
  final randomCoverage = Random(132);
  for (var n = 0; n < 300; n++) {
    List<int> words() => List.generate(
      randomCoverage.nextInt(50),
      (_) => randomCoverage.nextInt(3),
    );
    Set<String> keys(List<int> t) => {
      for (int j = 2; j < t.length; j++) t.sublist(j - 2, j + 1).join('/'),
    };
    final a = words(), b = words();
    final x = keys(a), y = keys(b);
    final shared = x.intersection(y).length;
    final limit = 1 + randomCoverage.nextInt(100);
    final pairs =
        phraseCoverage({'z': b.join(' '), 'a': a.join(' ')}, limit)['pairs']
            as List;
    int percent(Set<String> set) =>
        set.isEmpty ? 0 : (100 * shared / set.length).floor();
    expect(
      pairs.length == (max(percent(x), percent(y)) >= limit ? 1 : 0),
      'Filter $n',
    );
    if (pairs.isNotEmpty) {
      final match = pairs.single;
      expect(
        match['leftPercent'] == percent(x) &&
            match['rightPercent'] == percent(y) &&
            match['leftTriples'] == x.length &&
            match['rightTriples'] == y.length &&
            match['shared'] == shared,
        'Counts $n',
      );
    }
  }
  final indexed = indexTriples({
    'a': 'one two three',
    'b': 'one two three',
    'c': 'one two four',
  });
  expect(identical(indexed['a'], indexed['b']), 'Reuse identical text index');
  expect(
    !identical(indexed['a'], indexed['c']),
    'Distinct text stays distinct',
  );
  try {
    indexed['a']!.clear();
    throw StateError('Shared triple sets must be immutable.');
  } on UnsupportedError {
    // Shared sets cannot be modified by a caller.
  }
  expect(indexed['b']!.length == 1, 'Shared index is unchanged');
  final duplicate = 'a ' * 83334;
  rejects(() => indexTriples({'a': duplicate, 'b': duplicate, 'c': duplicate}));
  final exactDuplicates = 'a ' * 62500;
  expect(
    indexTriples({
          'a': exactDuplicates,
          'b': exactDuplicates,
          'c': exactDuplicates,
          'd': exactDuplicates,
        }).length ==
        4,
    'All duplicate words count toward the exact limit',
  );
  final equivalent = indexTriples({
    'original': 'alpha beta gamma alpha beta',
    'variant': 'BETA, GAMMA\nALPHA BETA GAMMA ALPHA',
    'different': 'alpha beta gamma alpha delta',
    'copy': 'alpha beta gamma alpha beta',
    'variantCopy': 'BETA, GAMMA\nALPHA BETA GAMMA ALPHA',
    'empty': '',
    'short': 'only two',
  });
  final canonical = equivalent['original']!;
  for (final name in ['variant', 'copy', 'variantCopy']) {
    expect(identical(canonical, equivalent[name]), 'Reuse equivalent sets');
  }
  expect(
    canonical is UnmodifiableSetView<WordTriple> &&
        canonical.length == 3 &&
        equivalent['different']!.length == 3 &&
        !identical(canonical, equivalent['different']),
    'Equal size alone is insufficient and shared sets are read-only',
  );
  expect(
    equivalent['empty']!.isEmpty && equivalent['short']!.isEmpty,
    'Empty sets stay ineligible',
  );
  final lower = 'a ' * 62499;
  final upper = 'A\n' * 62501;
  final equivalentAtLimit = {'a': lower, 'b': upper, 'aa': lower, 'bb': upper};
  final atLimit = indexTriples(equivalentAtLimit);
  expect(identical(atLimit['a'], atLimit['b']), 'Reuse at the word limit');
  rejects(() => indexTriples({...equivalentAtLimit, 'c': 'a'}));
  // Compare the bounded count with full set intersection at every minimum.
  // Pairs include disjoint sets, late matches and shared index instances.
  final sets = List.generate(
    64,
    (mask) => <WordTriple>{
      for (var bit = 0; bit < 6; bit++)
        if ((mask & (1 << bit)) != 0) (bit, bit + 1, bit + 2),
    },
  );
  for (final a in sets) {
    for (final b in sets) {
      final (smaller, larger) = a.length <= b.length ? (a, b) : (b, a);
      final shared = a.intersection(b).length;
      for (var required = 0; required <= smaller.length + 1; required++) {
        expect(
          countSharedTriples(smaller, larger, required) ==
              (shared >= required ? shared : null),
          'Exact shared count at required minimum $required',
        );
      }
      for (var percent = 1; percent <= 100; percent++) {
        final coverageRequired = (percent * smaller.length + 99) ~/ 100;
        final union = a.length + b.length - shared;
        final divisor = 100 + percent;
        final overlapRequired =
            (percent * (a.length + b.length) + divisor - 1) ~/ divisor;
        expect(
          (shared >= coverageRequired) ==
              (shared * 100 >= percent * smaller.length),
          'Coverage threshold equivalence',
        );
        expect(
          (shared >= overlapRequired) == (shared * 100 >= percent * union),
          'Overlap threshold equivalence',
        );
      }
    }
  }
  final counts = SharedTripleCounts();
  final left = TrackedTripleSet({(0, 1, 2), (1, 2, 3)});
  final right = TrackedTripleSet({(1, 2, 3), (2, 3, 4)});
  expect(counts.count(left, right, 2) == null, 'Reject below threshold');
  final rejectedLookups = right.lookups;
  expect(
    rejectedLookups > 0 &&
        counts.count(left, right, 2) == null &&
        counts.count(right, left, 2) == null &&
        left.lookups == 0 &&
        right.lookups == rejectedLookups,
    'Reuse a rejection in either order',
  );
  expect(counts.count(left, right, 1) == 1, 'Recompute for a lower threshold');
  final acceptedLookups = right.lookups;
  expect(
    acceptedLookups > rejectedLookups &&
        counts.count(right, left, 1) == 1 &&
        left.lookups == 0 &&
        right.lookups == acceptedLookups,
    'Reuse exact accepted count in reverse order',
  );
  expect(
    SharedTripleCounts().count(left, right, 1) == 1 &&
        right.lookups > acceptedLookups,
    'Keep results local to one comparison',
  );
  print('Word triple checks passed.');
}
