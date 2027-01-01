import 'dart:io';

import '../../desktop/lib/knowledge/knowledge.dart';

void check(bool value) {
  if (!value) throw StateError('Unexpected research result.');
}

void main() {
  final book = SourceBook.open('examples/knowledge');
  check(
    book.search('When does the greenhouse open?').single['file'] == 'garden.md',
  );
  check(book.search('the').length == 2);
  check(book.search('Wo ist die greenhouse?').length == 1);
  check(book.search('GREENHOUSE opens', phrase: true).single['line'] == 3);
  check(book.search('opens greenhouse', phrase: true).isEmpty);
  check(
    book.search('opens', file: 'workshop.txt', limit: 1).single['file'] ==
        'workshop.txt',
  );
  for (final run in [
    () => book.search('opens', limit: 0),
    () => book.search('opens', file: '../outside.md'),
  ]) {
    try {
      run();
      check(false);
    } on FormatException {
      continue;
    }
  }
  final hit = book.context('greenhouse').single;
  check(hit['neighbors'].last['line'] == 4);
  check(book.context('workshop').single['neighbors'].length == 1);
  final picks = book.extracts('opens tools greenhouse');
  check(
    picks.length == 2 &&
        picks.first['file'] == 'garden.md' &&
        picks.last['hash'] == book.hashes['workshop.txt'],
  );
  check(book.extracts('missing').isEmpty);
  final report = book.brief('greenhouse');
  check(
    report.contains('    The greenhouse opens') &&
        report.contains(book.hashes['garden.md']!) &&
        !report.contains('workshop'),
  );
  check(book.brief('absent').contains('No matching'));
  final suite = readObject(File('examples/retrieval.json'), 65536);
  final temp = Directory.systemTemp.createTempSync();
  try {
    final copy = exportCollection('examples/knowledge', temp);
    File('${copy.path}/garden.md').writeAsStringSync('No data.');
    final changed = SourceBook.open(copy.path);
    check(
      book.compareSearch(changed, suite)['regressions'].single == 'opening',
    );
    check(
      changed.compareSearch(book, suite)['improvements'].single == 'opening',
    );
  } finally {
    temp.deleteSync(recursive: true);
  }
  final auditDir = Directory.systemTemp.createTempSync();
  try {
    final dir = exportCollection('examples/knowledge', auditDir);
    for (final name in book.hashes.keys) {
      File('${dir.path}/$name').writeAsStringSync(' ' * 601);
    }
    final audit = SourceBook.open(dir.path).audit();
    check(
      audit['duplicates'].single.length == 2 &&
          audit['blank'].length == 2 &&
          audit['splitLines']['garden.md'] == 1,
    );
  } finally {
    auditDir.deleteSync(recursive: true);
  }
}
