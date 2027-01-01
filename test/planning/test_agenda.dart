import '../../desktop/lib/prompts/prompt_batch.dart';
import '../../desktop/lib/prompts/prompt_template.dart';

import 'dart:convert';

import '../../desktop/lib/planning/agenda.dart';
import '../prompts/test_prompt.dart' show check, reject;

void main() {
  final a = Agenda.open('examples/agenda');
  check(a.items.length == 4 && a.items.first.line == 3 && a.items[1].done);
  check(
    Agenda.parse({'a.md': '~~~\n- [ ] skip\n~~~\n+ [X] yes'}).items.single.done,
  );
  reject(() => Agenda.parse({'a.md': '- [ ] ${'x' * 4097}'}));
  check(a.through('2027-01-08').single.line == 3);
  check(agendaDate('2028-02-29') == '2028-02-29');
  reject(() => agendaDate('2027-02-29'));
  reject(() => deadline('due:2027-01-01 due:2027-01-02'));
  check(a.tagged('STUDY').single.line == 5 && a.tagged('stud').isEmpty);
  check(Agenda.parse({'a.md': '- [ ] fix #büro'}).tagged('BÜRO').length == 1);
  reject(() => a.tagged('a b'));
  check(a.plan.map((i) => i.line).join(',') == '5,3,6');
  reject(() => Agenda.parse({'a.md': '- [ ] conflicting !high !low'}).plan);
  final stats = a.stats('2027-01-09');
  check(
    stats['done'] == 1 &&
        stats['today'] == 1 &&
        stats['overdue'] == 1 &&
        stats['undated'] == 1,
  );
  check(a.stats('2027-01-07')['upcoming'] == 2);
  check(a.markdown().contains('line 5') && !a.markdown().contains('Reserve'));
  check(
    Agenda.parse({'a.md': '- [ ] <script>'})
        .markdown()
        .contains('    <script>'),
  );
  final calendar = a.calendar(DateTime.utc(2027, 1, 1));
  check(
    'BEGIN:VEVENT'.allMatches(calendar).length == 2 &&
        calendar.contains('DTSTART;VALUE=DATE:20270108') &&
        calendar.endsWith('END:VCALENDAR\r\n'),
  );
  final long = Agenda.parse({'a.md': '- [ ] ${'🌍' * 30},yes; due:2027-02-01'})
      .calendar(DateTime.utc(2027));
  check(long.split('\r\n').every((line) => utf8.encode(line).length <= 75));
  check(long.replaceAll('\r\n ', '').contains(r'\,yes\;'));
  reject(() => Agenda.parse({}).calendar(DateTime.utc(2027)));
  final batch = PromptBatch.parse(
    PromptTemplate.open('examples/prompts/next-step.prompt.json'),
    a.batch(2),
  );
  check(
    batch.rows.length == 2 && batch.rows.first.task.contains('Review notes'),
  );
  check(!jsonEncode(a.batch(2)).contains('notes.md'));
  reject(() => a.batch(21));
  reject(() => a.batch(0));
  reject(() => Agenda.parse({}).batch(1));
}
