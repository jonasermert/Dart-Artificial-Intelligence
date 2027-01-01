import 'dart:io';

import '../../desktop/lib/knowledge/links.dart';
import '../../desktop/lib/knowledge/repair.dart';
import '../prompts/test_prompt.dart' show check, reject;

void main() {
  final handbook = StringBuffer();
  for (int i = 1; i <= 400; i++) {
    handbook.writeln(
      '## **Chapter $i**\n[Go](#chapter-$i)\n## Use `dart` $i\n[Read](#use-dart-$i)',
    );
  }
  final manual = LinkIndex({'manual.md': handbook.toString()});
  check(manual.links.length == 800 && manual.issues.isEmpty);
  const dir = 'examples/links/after';
  final index = LinkIndex.open(dir);
  check(index.targets('guide.md').last == 'guide.md#setup');
  check(
    LinkIndex({'my page.md': '# A\n# A'}).targets('my page.md').last ==
        'my%20page.md#a-1',
  );
  reject(() => index.targets('../secret.md'));
  final repeated = LinkIndex({'a.md': '`[x](no)` [x](bad) [x](bad)'}).broken;
  check(repeated.length == 2 && repeated.last['column'] == 24);
  reject(() => index.issue(0));
  check(index.options(index.issue(2)).single == 'guide.md#setup');
  final typo = LinkIndex({'a.md': '[go](GUIDE.md)', 'guide.md': ''});
  check(typo.options(typo.issue(1)).first == 'guide.md');
  reject(() => index.propose(1, 'https://example.invalid'));
  reject(() => index.propose(1, 'guide.md#unknown'));
  const source = '😀 `[x](bad)` [x](bad) [x](bad)\r\n';
  final sample = LinkIndex({'a.md': source});
  check(
    replaceLinks(source, [sample.propose(2, 'a.md')]) ==
        '😀 `[x](bad)` [x](bad) [x](a.md)\r\n',
  );
  final job = Repair.open(dir, 'examples/links/repairs.json');
  check(
    job.remaining == 0 && job.output['guide.md']!.contains('[Old](notes.md)'),
  );
  const fix = {'id': 1, 'target': 'notes.md'};
  reject(
    () => Repair.build(job.book, {
      'edits': [fix, fix],
    }),
  );
  check(
    Repair.build(job.book, {
          'edits': [fix],
        }).remaining ==
        1,
  );
  final temp = Directory.systemTemp.createTempSync('repair-test-');
  try {
    final digest = job.review(temp.path)['approval'];
    check(
      digest != job.review('.')['approval'] &&
          digest !=
              Repair.build(job.book, {
                'edits': [fix],
              }).review(temp.path)['approval'],
    );
  } finally {
    temp.deleteSync(recursive: true);
  }
  final root = Directory.systemTemp.createTempSync('test-save-');
  try {
    reject(() => job.save(root.path, 'wrong'));
    check(root.listSync().isEmpty);
    final saved = job.save(root.path, job.review(root.path)['approval']);
    check(
      LinkIndex.open(saved['directory']).broken.isEmpty &&
          LinkIndex.open(dir).broken.length == 2,
    );
  } finally {
    root.deleteSync(recursive: true);
  }
  final parent = Directory.systemTemp.createTempSync('test-verify-');
  try {
    final token = job.review(parent.path)['approval'];
    final path = job.save(parent.path, token)['directory'];
    check(job.verify(path, token)['valid']);
    reject(() => job.verify(path, 'invalid'));
    File('$path/notes.md').writeAsStringSync('changed');
    reject(() => job.verify(path, token));
  } finally {
    parent.deleteSync(recursive: true);
  }
}
