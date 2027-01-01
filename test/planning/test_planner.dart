import '../../desktop/lib/prompts/prompt_batch.dart';
import '../../desktop/lib/prompts/prompt_template.dart';
import '../../desktop/lib/planning/agenda.dart';
import '../../desktop/lib/planning/planner.dart';
import '../prompts/test_prompt.dart' show check, reject;

void main() {
  final a = Agenda.parse({
    'work.md': '- [ ] Read minutes:45 !high due:2027-01-08\n- [ ] Walk minutes:15\n- [ ] Write\n- [x] Done minutes:50',
  });
  check(a.effort['minutes'] == 90 && a.effort['defaulted'] == 1);
  for (final token in [
    'minutes:0',
    'minutes:721',
    'minutes:5 minutes:5',
    'minutes:1.5',
  ]) {
    reject(() => Agenda.parse({'a.md': '- [ ] Task $token'}).effort);
  }
  final w = Availability.open('examples/agenda/windows.json');
  check(w.info['minutes'] == 90);
  Map<String, dynamic> row(String start, String end) => {
    'date': '2027-01-09',
    'start': start,
    'end': end,
  };
  Availability windows(List rows) =>
      Availability.parse({'schema': 1, 'windows': rows});
  reject(() => windows([row('09:00', '10:00'), row('09:30', '10:30')]));
  reject(() => windows([row('10:60', '11:30')]));
  reject(() => windows([row('11:00', '10:30')]));
  check(
    windows([row('11:00', '11:10'), row('10:00', '11:00')])
            .windows
            .first
            .start ==
        600,
  );
  final plan = TimePlan(a, w);
  check(
    plan.slots.length == 3 &&
        plan.remaining.isEmpty &&
        plan.slots[1].json['end'] == '10:00',
  );
  final short = TimePlan(a, windows([row('09:00', '09:30')]));
  check(short.slots.single.item.line == 2 && short.remaining.length == 2);
  final later = TimePlan(a, windows([row('14:00', '15:30')]));
  check(
    later.late.single.item.line == 1 &&
        plan.late.isEmpty &&
        short.risks['unscheduledMinutes'] == 75,
  );
  check(
    plan.compare(short)['lost'].length == 2 &&
        short.compare(plan)['gained'].length == 2,
  );
  check(
    plan.compare(later)['moved'].length == 3 &&
        plan.compare(plan)['moved'].isEmpty,
  );
  check(
    short.markdown().contains('Unscheduled (2)') &&
        short.markdown().contains('45 min  work.md:1'),
  );
  check(
    later.markdown().contains('[late]') &&
        plan.markdown().contains('09:00–09:45'),
  );
  final stamp = DateTime.utc(2027);
  final cal = plan.calendar(stamp);
  check(
    cal.contains('DTSTART:20270108T090000\r\nDTEND:20270108T094500') &&
        cal.contains('DTSTAMP:20270101T000000Z'),
  );
  reject(() => TimePlan(a, windows([row('11:00', '11:01')])).calendar(stamp));
  final template = PromptTemplate.open(
    'examples/prompts/next-step.prompt.json',
  );
  check(PromptBatch.parse(template, plan.batch('2027-01-08')).rows.length == 2);
  reject(() => plan.batch('2027-01-10'));
  reject(
    () => TimePlan(
      Agenda.parse({
        'a.md': List.filled(21, '- [ ] Task minutes:1').join('\n'),
      }),
      w,
    ).batch('2027-01-08'),
  );
}
