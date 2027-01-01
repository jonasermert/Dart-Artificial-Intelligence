import '../../desktop/lib/prompts/prompt_template.dart';
import '../../desktop/lib/knowledge/changes.dart';
import '../prompts/test_prompt.dart' show check, reject;

Future<void> main() async {
  const a = 'examples/changes/before', b = 'examples/changes/after';
  final c = Comparison.open(a, b);
  check(c.changed.single == 'guide.md' && c.summary['modified'].length == 1);
  check(Comparison.open(a, a).changed.isEmpty);
  reject(() => c.status('../guide.md'));
  final rows = c.diff('guide.md');
  check(
    rows[2]['before'] == 3 && rows[3]['after'] == 3 && rows[3]['kind'] == 'add',
  );
  check(
    lineDiff('a\na\nb', 'a\nb').where((r) => r['kind'] == 'remove').length == 1,
  );
  check(
    lineDiff('', 'new').single['after'] == 1 &&
        lineDiff('old', '').single['before'] == 1,
  );
  reject(() => lineDiff('a\n' * 2001, ''));
  check(
    c.context('guide.md', 0).length == 2 &&
        c.context('guide.md', 1).length == 4,
  );
  reject(() => c.context('guide.md', 6));
  check(
    c.stats['added'] == 1 &&
        c.stats['removed'] == 1 &&
        !c.stats.toString().contains('Doors'),
  );
  final findings = scanEdits(
    lineDiff('person@example.invalid', 'token=EXAMPLE'),
  );
  check(
    findings.length == 2 &&
        findings.first['side'] == 'before' &&
        findings.last['side'] == 'after' &&
        !findings.toString().contains('EXAMPLE'),
  );
  check(c.findings.isEmpty);
  check(
    c.markdown().contains('- 3  Doors open at 09:00.') &&
        c.markdown().contains('+ 3  Doors open at 10:00.'),
  );
  final review = c.review(
    'guide.md',
    model: 'local',
    origin: Uri.parse('http://localhost:11434'),
  );
  check(review.report['requests'] == 1 && review.task.contains('10:00'));
  check(
    review.digest !=
        c.review('guide.md', model: 'other', origin: review.origin).digest,
  );
  reject(() => Comparison.open(a, a).review('guide.md'));
  reject(() => review.execute('stale'));
  reject(
    () => Comparison.open(b, a)
        .review('guide.md', model: review.model, origin: review.origin)
        .execute(review.digest),
  );
}
