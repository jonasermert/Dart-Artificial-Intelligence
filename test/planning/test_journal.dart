import '../../desktop/lib/prompts/prompt_batch.dart';
import '../../desktop/lib/prompts/prompt_template.dart';
import '../../desktop/lib/planning/agenda.dart';
import '../../desktop/lib/planning/journal.dart';
import '../prompts/test_prompt.dart' show check, reject;

void main() {
  check(Journal.open('examples/journal').entries.isNotEmpty);
  const first =
      '# 2027-01-08 · One\n## Decisions\n- Choose Dart.\n## Actions\n- [x] Read\n- [ ] Write';
  const second =
      '# 2027-01-09 · Two\n## Decisions\n- Use Flutter.\n## Actions\n- [ ] Review !high';
  final j = Journal.parse({'b.md': second, 'a.md': first});
  check(j.entries.first.title == 'One');
  for (final s in [
    '',
    '# 2027-02-29 · Bad\n## Checks\n- No',
    '$first\n## Actions\n- [ ] Copy',
    '$second\n- Invalid',
  ]) {
    reject(() => Journal.parse({'a.md': s}));
  }
  check(j.show('a.md')['notes'].first['line'] == 3);
  reject(() => j.show('../a.md'));
  check(
    j.find('DART')['hits'].single['file'] == 'a.md' &&
        j.find('.*')['total'] == 0,
  );
  reject(() => j.find(' '));
  final many = Journal.parse({
    'm.md': first + List.filled(51, '\n- [ ] More').join(),
  }).find('more');
  check(many['total'] == 51 && many['hits'].length == 50);
  check(
    j.decisions('2027-01-08', '2027-01-08').single['decision'] ==
        'Choose Dart.',
  );
  reject(() => j.decisions('2027-01-09', '2027-01-08'));
  final queue = j.actions.plan;
  check(
    queue.length == 2 && queue.first.file == 'b.md' && queue.last.line == 6,
  );
  check(
    Journal.parse({'a.md': first.replaceFirst('Choose Dart.', '[ ] Skip')})
            .actions
            .plan
            .length ==
        1,
  );
  check(
    j.audit['open'] == 2 &&
        j.audit['completed'] == 1 &&
        j.audit['missing']['a.md'].contains('Checks'),
  );
  check(!j.audit.toString().contains('Choose Dart'));
  final report = j.handoff();
  check(
    report.contains('Use Flutter.') &&
        !report.contains('Choose Dart.') &&
        report.contains('a.md:6  Write') &&
        !report.contains('Read') &&
        report.contains('Open actions (2)'),
  );
  final template = PromptTemplate.open(
    'examples/prompts/next-step.prompt.json',
  );
  check(PromptBatch.parse(template, j.actions.batch(1)).rows.length == 1);
  reject(() => j.actions.batch(21));
  reject(() => j.actions.batch(0));
}
