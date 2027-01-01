import 'package:crypto/crypto.dart';

import 'dart:io';

import '../knowledge/knowledge.dart' show readObject;

import 'dart:convert';

import 'agenda.dart';
import '../core/core.dart';

const scheduleHelp = '''dai schedule batch DIRECTORY FILE YYYY-MM-DD
dai schedule calendar DIRECTORY FILE
dai schedule markdown DIRECTORY FILE
dai schedule compare DIRECTORY BEFORE AFTER
dai schedule risks DIRECTORY FILE
dai schedule plan DIRECTORY FILE
dai schedule windows FILE
dai schedule effort DIRECTORY''';

extension TaskTime on AgendaItem {
  int? get estimate {
    final values = text
        .split(RegExp(r'\s+'))
        .where((t) => t.startsWith('minutes:'))
        .toList();
    if (values.isEmpty) return null;
    if (values.length != 1 ||
        !RegExp(r'^minutes:[1-9][0-9]{0,2}$').hasMatch(values.single))
      throw FormatException('Use one minutes:1 to minutes:720 token.');
    final value = int.parse(values.single.substring(8));
    if (value > 720) throw FormatException('A task cannot exceed 720 minutes.');
    return value;
  }

  int get minutes => estimate ?? 30;
}

extension Effort on Agenda {
  Json get effort {
    int total = 0, defaults = 0, open = 0;
    for (final item in items.where((i) => !i.done)) {
      final value = item.estimate;
      if (value == null) defaults++;
      total += value ?? 30;
      open++;
    }
    return {
      'tasks': open,
      'minutes': total,
      'defaulted': defaults,
      'defaultMinutes': 30,
    };
  }
}

String scheduleCommand(List<String> args) {
  switch (args) {
    case []:
    case ['--help']:
      return scheduleHelp;
    case ['effort', final dir]:
      return jsonEncode(Agenda.open(dir).effort);
    case ['windows', final file]:
      return jsonEncode(Availability.open(file).info);
    case ['plan', final dir, final file]:
      return jsonEncode(TimePlan.open(dir, file).json);
    case ['risks', final dir, final file]:
      return jsonEncode(TimePlan.open(dir, file).risks);
    case ['compare', final dir, final before, final after]:
      final a = Agenda.open(dir);
      return jsonEncode(
        TimePlan(
          a,
          Availability.open(before),
        ).compare(TimePlan(a, Availability.open(after))),
      );
    case ['markdown', final dir, final file]:
      return TimePlan.open(dir, file).markdown();
    case ['calendar', final dir, final file]:
      return TimePlan.open(dir, file).calendar(DateTime.now());
    case ['batch', final dir, final file, final date]:
      return jsonEncode(TimePlan.open(dir, file).batch(date));
    default:
      throw FormatException(scheduleHelp);
  }
}

typedef Window = ({String date, int start, int end});
int _clock(dynamic s) {
  if (s is! String || !RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d$').hasMatch(s))
    throw FormatException('Expected HH:MM.');
  return int.parse(s.substring(0, 2)) * 60 + int.parse(s.substring(3));
}

int _order(Window a, Window b) =>
    a.date == b.date ? a.start.compareTo(b.start) : a.date.compareTo(b.date);

class Availability {
  final List<Window> windows;
  Availability._(this.windows);
  factory Availability.open(String file) =>
      Availability.parse(readObject(File(file), 65536));
  factory Availability.parse(Json data) {
    final rows = data['windows'];
    if (data.length != 2 ||
        data['schema'] != 1 ||
        data['schema'] is! int ||
        rows is! List ||
        rows.isEmpty ||
        rows.length > 64)
      throw FormatException('Expected schema 1 with 1 to 64 windows.');
    final w = <Window>[];
    for (final row in rows) {
      if (row is! Map || row.length != 3 || row['date'] is! String)
        throw FormatException('Expected date, start and end.');
      final start = _clock(row['start']), end = _clock(row['end']);
      if (start >= end) throw FormatException('End must follow start.');
      w.add((date: agendaDate(row['date']), start: start, end: end));
    }
    w.sort(_order);
    for (int i = 1; i < w.length; i++) {
      if (w[i].date == w[i - 1].date && w[i].start < w[i - 1].end)
        throw FormatException('Overlapping windows.');
    }
    return Availability._(List.unmodifiable(w));
  }
  Json get info => {
    'windows': windows.length,
    'minutes': windows.fold<int>(0, (n, w) => n + w.end - w.start),
  };
}

String _time(int m) =>
    (m ~/ 60).toString().padLeft(2, '0') +
    ':' +
    (m % 60).toString().padLeft(2, '0');

class Slot {
  final AgendaItem item;
  final Window time;
  Slot(this.item, this.time);
  Json get json => {
    ...item.json,
    'date': time.date,
    'start': _time(time.start),
    'end': _time(time.end),
  };
}

class TimePlan {
  final List<Slot> slots;
  final List<AgendaItem> remaining;
  TimePlan._(this.slots, this.remaining);
  factory TimePlan.open(String dir, String file) =>
      TimePlan(Agenda.open(dir), Availability.open(file));
  factory TimePlan(Agenda agenda, Availability availability) {
    final assigned = <Slot>[], left = <AgendaItem>[];
    final w = availability.windows, cursor = w.map((v) => v.start).toList();
    for (final item in agenda.plan) {
      final minutes = item.minutes;
      final i = cursor.indexed
          .where((pair) => pair.$2 + minutes <= w[pair.$1].end)
          .firstOrNull
          ?.$1;
      if (i == null) {
        left.add(item);
        continue;
      }
      assigned.add(
        Slot(item, (
          date: w[i].date,
          start: cursor[i],
          end: cursor[i] + minutes,
        )),
      );
      cursor[i] += minutes;
    }
    assigned.sort((a, b) => _order(a.time, b.time));
    return TimePlan._(List.unmodifiable(assigned), List.unmodifiable(left));
  }
  Json get json => {
    'slots': [for (final s in slots) s.json],
    'unscheduled': [for (final i in remaining) i.json],
  };
}

extension Deadlines on TimePlan {
  List<Slot> get late => slots
      .where(
        (s) => s.item.due != null && s.time.date.compareTo(s.item.due!) > 0,
      )
      .toList();
  Json get risks => {
    'late': [for (final s in late) s.json],
    'unscheduled': [for (final i in remaining) i.json],
    'unscheduledMinutes': remaining.fold<int>(0, (n, i) => n + i.minutes),
  };
}

extension Scenario on TimePlan {
  Map<(String, int), Window> get _index => {
    for (final s in slots) (s.item.file, s.item.line): s.time,
  };
  Json compare(TimePlan other) {
    final before = _index, after = other._index;
    Json ref((String, int) key) => {'file': key.$1, 'line': key.$2};
    return {
      'gained': [
        for (final k in after.keys)
          if (!before.containsKey(k)) ref(k),
      ],
      'lost': [
        for (final k in before.keys)
          if (!after.containsKey(k)) ref(k),
      ],
      'moved': [
        for (final k in after.keys)
          if (before.containsKey(k) && before[k] != after[k]) ref(k),
      ],
    };
  }
}

extension Timetable on TimePlan {
  String markdown() {
    final out = StringBuffer(
      '# Time plan (' + slots.length.toString() + ')\n\n',
    );
    String label(AgendaItem i) => clean('${i.file}:${i.line}  ${i.text}');
    final delayed = late.toSet();
    for (final s in slots) {
      final t = s.time;
      out.writeln(
        '    ${t.date} ${_time(t.start)}–${_time(t.end)}  ${delayed.contains(s) ? "[late] " : ""}${label(s.item)}',
      );
    }
    out.writeln('\n## Unscheduled (${remaining.length})\n');
    for (final i in remaining) {
      out.writeln('    ${i.minutes} min  ${label(i)}');
    }
    return out.toString();
  }
}

extension SlotCalendar on TimePlan {
  String calendar(DateTime now) {
    if (slots.isEmpty) throw FormatException('No scheduled tasks.');
    final stamp =
        now
            .toUtc()
            .toIso8601String()
            .split('.')
            .first
            .replaceAll(RegExp('[-:]'), '') +
        'Z';
    final lines = [
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//dai//Time Plan//EN',
    ];
    for (final slot in slots) {
      final i = slot.item, t = slot.time;
      final id = sha256.convert(
        utf8.encode(jsonEncode(['schedule', i.file, i.line, i.text])),
      );
      String local(int m) =>
          t.date.replaceAll('-', '') +
          'T' +
          _time(m).replaceAll(':', '') +
          '00';
      lines.addAll([
        'BEGIN:VEVENT',
        'UID:$id@dai.invalid',
        'DTSTAMP:$stamp',
        'DTSTART:${local(t.start)}',
        'DTEND:${local(t.end)}',
        'SUMMARY:' + escapeIcsText(i.text),
        'END:VEVENT',
      ]);
    }
    return lines.map(foldIcsLine).join('\r\n') + '\r\nEND:VCALENDAR\r\n';
  }
}

extension DayBatch on TimePlan {
  Json batch(String date) {
    agendaDate(date);
    final day = slots.where((s) => s.time.date == date).toList();
    if (day.isEmpty || day.length > 20)
      throw FormatException('Choose a day with 1 to 20 assigned tasks.');
    final data = {
      'schema': 1,
      'rows': [
        for (final (index, s) in day.indexed)
          {
            'id': 'slot_${index + 1}',
            'values': {'task': s.item.text},
          },
      ],
    };
    if (utf8.encode(jsonEncode(data)).length >= 262144)
      throw FormatException('Batch too large.');
    return data;
  }
}
