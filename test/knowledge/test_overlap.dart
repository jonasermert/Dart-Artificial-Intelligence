import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/knowledge/knowledge.dart';
import '../prompts/test_prompt.dart' show check, reject;

Future<void> main() async {
  final location = jsonDecode(
    await knowledgeCommand([
      'locate',
      'examples/overlap',
      'original.md',
      'revised.md',
    ]),
  );
  check(
    location['found'] &&
        location['leftLine'] == 1 &&
        location['rightLine'] == 1 &&
        location.length == 3,
  );
  final sample = SourceBook.open('examples/overlap');
  final result = sample.overlap(71);
  check(result['tooShort'].single == 'index.txt');
  final pair = result['pairs'].single;
  check(
    pair['left'] == 'original.md' &&
        pair['shared'] == 5 &&
        pair['union'] == 7 &&
        pair['percent'] == 71,
  );
  check(
    !jsonEncode(result).contains('morning') &&
        sample.overlap(72)['pairs'].isEmpty,
  );
  final markdown = await knowledgeCommand([
    'overlap-report',
    'examples/overlap',
    '71',
  ]);
  check(
    markdown.contains('| 1 | 2 | 5 | 7 | 71% | no |') &&
        markdown.contains('Files with fewer than three words: 3') &&
        !markdown.contains('original.md') &&
        !markdown.contains('revised.md') &&
        !markdown.contains('morning') &&
        !markdown.contains('examples/overlap'),
  );
  check(
    (await knowledgeCommand(['overlap-report', 'examples/overlap', '72']))
        .contains('No matching pairs at this threshold.'),
  );
  reject(() => sample.overlap(0));
  reject(() => sample.overlap(101));
  final dir = Directory.systemTemp.createTempSync('overlap-');
  try {
    void write(String name, String text) =>
        File('${dir.path}/$name').writeAsStringSync(text);
    write('sources.json', '{"schema":1,"files":["z.md","a.md","b.md"]}');
    write('z.md', 'ÜBER, den See!');
    write('a.md', 'über den see');
    write('b.md', 'über den see');
    final pairs = SourceBook.open(dir.path).overlap(100)['pairs'];
    check(
      pairs.length == 3 &&
          pairs.first['identicalBytes'] &&
          !pairs.last['identicalBytes'],
    );
    write('z.md', 'before über den see after');
    final report = jsonDecode(
      await knowledgeCommand(['coverage', dir.path, '100']),
    );
    check(
      report['pairs'].length == 3 && report['pairs'].last['rightPercent'] == 33,
    );
    check(SourceBook.open(dir.path).overlap(100)['pairs'].length == 1);
    write('a.md', 'one two three');
    write('b.md', 'one two three four');
    write('z.md', 'two three four');
    Future<dynamic> groups(int threshold) async =>
        jsonDecode(await knowledgeCommand(['groups', dir.path, '$threshold']));
    final group = (await groups(50))['groups'].single;
    check(
      group['direct'].length == 2 &&
          group['indirectPaths'].single.join(',') == 'a.md,b.md,z.md',
    );
    check((await groups(51))['isolated'].length == 3);
    final next = Directory('${dir.path}/next')..createSync();
    void update(String name, String text) =>
        File('${next.path}/$name').writeAsStringSync(text);
    update(
      'sources.json',
      '{"schema":1,"files":["a.md","b.md","z.md","short.txt"]}',
    );
    update('a.md', 'one two three four');
    update('b.md', 'one two three');
    update('z.md', 'two three four');
    update('short.txt', 'one');
    final changes = jsonDecode(
      await knowledgeCommand(['overlap-diff', dir.path, next.path, '50']),
    );
    final kept = changes['persistent'].single;
    check(
      kept['left'] == 'a.md' &&
          kept['right'] == 'b.md' &&
          kept['before']['percent'] == 50 &&
          kept['after']['percent'] == 50 &&
          changes['new'].single['left'] == 'a.md' &&
          changes['resolved'].single['left'] == 'b.md' &&
          changes['addedFiles'].single == 'short.txt' &&
          changes['tooShortAfter'].single == 'short.txt' &&
          !jsonEncode(changes).contains('three'),
    );
    final reverse = jsonDecode(
      await knowledgeCommand(['overlap-diff', next.path, dir.path, '50']),
    );
    check(
      reverse['removedFiles'].single == 'short.txt' &&
          reverse['new'].single['left'] == 'b.md' &&
          reverse['resolved'].single['left'] == 'a.md',
    );
    write('z.md', 'a ' * 126000);
    write('b.md', 'b ' * 126000);
    reject(() => SourceBook.open(dir.path).overlap(1));
  } finally {
    dir.deleteSync(recursive: true);
  }
}
