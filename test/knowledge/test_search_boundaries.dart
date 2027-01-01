import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/knowledge/knowledge.dart';

void check(bool ok, String context) {
  if (!ok) throw StateError(context);
}

void main() {
  final dir = Directory.systemTemp.createTempSync('search-boundaries-');
  try {
    File('${dir.path}/sources.json').writeAsStringSync(
      jsonEncode({
        'schema': 1,
        'files': ['note.md'],
      }),
    );
    final lines = [
      '${'x' * 597} cafe\u0301',
      '${'z' * 1200} end',
      '${'p' * 598} 𐐀word end',
      '${'q' * 599}🌱 term',
      '${'r' * 599} ${'t' * 600}',
      '${'u' * 599} abc',
    ];
    File('${dir.path}/note.md').writeAsStringSync(lines.join('\n'));
    final book = SourceBook.open(dir.path);

    void exact(String query, int line, int offset) {
      final hit = book.search(query).single;
      final excerpt = hit['text'] as String;
      check(hit['line'] == line && hit['offset'] == offset, 'Location');
      check(excerpt.length <= 600, 'Bounded excerpt');
      check(
        lines[line - 1].substring(offset, offset + excerpt.length) == excerpt,
        'Exact source excerpt',
      );
      check(utf8.decode(utf8.encode(excerpt)) == excerpt, 'Valid Unicode');
      final preview = book.preview(query);
      check(
        preview.passages.single['text'] == excerpt,
        'Exact evidence excerpt',
      );
    }

    // A word that straddles the original fixed window must remain searchable.
    exact('cafe\u0301', 1, 598);
    check(book.search('ca').isEmpty, 'No invented first fragment');
    check(book.search('fe\u0301').isEmpty, 'No invented final fragment');
    check(book.search('z' * 600).isEmpty, 'No fragment of an oversized token');
    exact('𐐨word', 3, 599);
    exact('term', 4, 599);
    exact('t' * 600, 5, 600);
    exact('abc', 6, 600);
    check(
      book.search('cafe', phrase: true).single['line'] == 1,
      'Literal substring',
    );
    // Sweep each length near the boundary and verify that exact source
    // offsets survive different Unicode token widths and delimiters.
    for (final word in ['cafe\u0301', 'किताब', '𐐀word', 'abc']) {
      for (var prefix = 590; prefix <= 610; prefix++) {
        final line = '${'v' * prefix} $word';
        File('${dir.path}/note.md').writeAsStringSync(line);
        final hit = SourceBook.open(dir.path).search(word.toLowerCase()).single;
        final offset = hit['offset'] as int;
        final text = hit['text'] as String;
        check(text.contains(word), 'Complete token at $prefix');
        check(line.substring(offset, offset + text.length) == text, 'Offset');
        check(text.length <= 600, 'Maximum passage length');
      }
    }
    print('Search excerpt boundary checks passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
