import '../../desktop/lib/knowledge/word_triples.dart';

void check(bool ok, String context) {
  if (!ok) throw StateError(context);
}

void main() {
  // A single real word must never produce a complete three-word match.
  for (final word in ['किताब', 'مَرْحَبًا', 'สวัสดี', 'a\u0301b\u0301c']) {
    final texts = {'left': word, 'right': word};
    final report = phraseCoverage(texts, 100);
    check(
      report['tooShort'].length == 2 && report['pairs'].isEmpty,
      'Single marked word',
    );
    check(
      locateOverlap(texts, 'left', 'right')['found'] == false,
      'No false phrase',
    );
  }
  // Retain distinct marks and do not silently erase accents.
  final distinct = {'left': 'cafe\u0301 den See', 'right': 'cafe den See'};
  check(phraseCoverage(distinct, 100)['pairs'].isEmpty, 'Preserve accent');
  final texts = {
    'left': '\u0301\nकि\nताब यहाँ है\nकिताब यहाँ है',
    'right': 'किताब यहाँ है',
  };
  final hit = locateOverlap(texts, 'left', 'right');
  check(
    hit['leftLine'] == 4 && hit['rightLine'] == 1,
    'Marked phrase location',
  );

  // Unattached marks and punctuation cannot become words.
  final marks = {'a': '\u0301 \u093f \u064e', 'b': 'one two three'};
  check(phraseCoverage(marks, 1)['tooShort'].single == 'a', 'Mark-only input');
  final withNumbers = {'left': '12\u0308 तीन 四', 'right': '12\u0308 तीन 四'};
  check(
    phraseCoverage(withNumbers, 100)['pairs'].single['shared'] == 1,
    'Numeric marks',
  );
  // Join controls used in Persian and Indic orthography continue words.
  for (final word in ['می\u200cروم', 'क्\u200dष्\u200dण', 'a\u200cb\u200dc']) {
    check(collectionWords(word).single == word, 'Preserve joined word');
    final texts = {'left': word, 'right': word};
    check(
      phraseCoverage(texts, 100)['pairs'].isEmpty,
      'No joined false triple',
    );
  }
  check(collectionWords('\u200c\u200d').isEmpty, 'Detached join controls');
  check(
    collectionWords('ണ്\u200d').single == 'ണ്\u200d',
    'Preserve trailing orthographic joiner',
  );
  check(
    collectionWords('👩\u200d💻 abc').single == 'abc',
    'Emoji joiner cannot start a word',
  );
  check(
    phraseCoverage({
      'left': 'a\u200cb two three',
      'right': 'ab two three',
    }, 100)['pairs'].isEmpty,
    'Preserve join control distinction',
  );
  print('Combining mark and join control word boundary tests passed.');
}
