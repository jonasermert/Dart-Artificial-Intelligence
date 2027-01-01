import '../../desktop/lib/knowledge/word_triples.dart';

void check(bool ok, String context) {
  if (!ok) throw StateError(context);
}

void main() {
  // A deliberately reordered manifest, including names with markup characters.
  final names = ['private-z.md', 'private-a.md', 'private-short.md'];
  final report = {
    'minimum': 71,
    'files': 3,
    'tooShort': ['private-short.md'],
    'pairs': [
      {
        'left': 'private-a.md',
        'right': 'private-z.md',
        'shared': 5,
        'union': 7,
        'percent': 71,
        'identicalBytes': false,
        'ignored': 'PRIVATE-RAW-SOURCE',
      },
    ],
    'ignored': 'PRIVATE-DIGEST',
  };
  final markdown = overlapMarkdown(names, report);
  check(markdown.contains('| 1 | 2 | 5 | 7 | 71% | no |'), 'Manifest index');
  check(
    markdown.contains('Files with fewer than three words: 3'),
    'Short file index',
  );
  check(
    !names.any(markdown.contains) && !markdown.contains('PRIVATE-'),
    'Privacy',
  );
  check(markdown == overlapMarkdown(names, report), 'Determinism');
  check(
    overlapMarkdown(names, {
      ...report,
      'pairs': [],
    }).contains('No matching pairs at this threshold.'),
    'Empty result',
  );
  final renamed = ['<private>|x', '<private>|y', '[private]'];
  final same = overlapMarkdown(renamed, {
    ...report,
    'tooShort': [renamed.last],
    'pairs': [
      {
        'left': renamed[1],
        'right': renamed[0],
        'shared': 5,
        'union': 7,
        'percent': 71,
        'identicalBytes': false,
      },
    ],
  });
  check(same == markdown, 'No text interpolation');

  // Maximum collection size: pair rows are identifiable even when names differ
  // from manifest order and the pair report is sorted in reverse.
  final many = List.generate(64, (i) => 'private-file-${64 - i}.md');
  final pairs = [
    for (final (i, left) in many.indexed)
      for (final right in many.skip(i + 1))
        {
          'left': left,
          'right': right,
          'shared': 1,
          'union': 1,
          'percent': 100,
          'identicalBytes': true,
        },
  ];
  final large = overlapMarkdown(many, {
    'minimum': 100,
    'files': 64,
    'tooShort': <String>[],
    'pairs': pairs.reversed.toList(),
  });
  final rows = large
      .split('\n')
      .where((line) => RegExp(r'^\| \d+ \|').hasMatch(line))
      .toSet();
  check(
    rows.length == 2016 && large.contains('Matching pairs: 2016'),
    '64 files',
  );
  for (int i = 1; i <= 64; i++) {
    for (int j = i + 1; j <= 64; j++) {
      check(rows.contains('| $i | $j | 1 | 1 | 100% | yes |'), 'Pair $i $j');
    }
  }
  check(
    !large.contains('private-file-') && large.length < 100000,
    'Bounded and redacted',
  );
  final short = overlapMarkdown(many, {
    'minimum': 1,
    'files': 64,
    'tooShort': many.reversed.toList(),
    'pairs': [],
  });
  check(
    short.contains(
      'Files with fewer than three words: ${List.generate(64, (i) => i + 1).join(", ")}',
    ),
    'Many short files',
  );
  print('Markdown privacy, formatting and all 2016 indexed rows passed.');
}
