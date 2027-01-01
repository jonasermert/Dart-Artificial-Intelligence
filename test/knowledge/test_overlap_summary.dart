import '../../desktop/lib/knowledge/word_triples.dart';

void check(bool value, String context) {
  if (!value) throw StateError(context);
}

void main() {
  for (var n = 1; n <= 100; n++) {
    check(parseOverlapThreshold('$n') == n, 'Threshold $n');
  }
  for (final value in [
    '',
    '0',
    '-1',
    '101',
    '1.5',
    'text',
    '0x64',
    '1e2',
    '9999999999999999999999999999',
  ]) {
    check(parseOverlapThreshold(value) == null, 'Invalid threshold');
  }
  check(parseOverlapThreshold(' 70 ') == 70, 'Whitespace');
  final pairs = List.generate(
    51,
    (i) => {
      'left': 'file$i.md',
      'right': 'other$i.md',
      'percent': 71,
      'identicalBytes': i == 0,
    },
  );
  final summary = overlapSummary({
    'minimum': 70,
    'pairs': pairs,
    'tooShort': ['short.md'],
  });
  check(
    summary.startsWith('Document overlap · 70% minimum · 51 pairs'),
    'Header',
  );
  check(
    summary.contains('71% · file0.md ↔ other0.md · identical bytes'),
    'Duplicate',
  );
  check(
    summary.contains('file49.md') && !summary.contains('file50.md'),
    'Display limit',
  );
  check(
    summary.contains('Showing 50 pairs') &&
        summary.contains('Fewer than three words: 1'),
    'Notes',
  );
  check(!summary.contains('short.md'), 'Short filenames');
  final empty = overlapSummary({'minimum': 72, 'pairs': [], 'tooShort': []});
  check(
    empty.contains('72% minimum · 0 pairs') && !empty.contains('Showing 50'),
    'No matches',
  );
  print(
    'All 100 valid thresholds, invalid values and desktop summary checks passed.',
  );
}
