import 'package:crypto/crypto.dart';

import 'dart:convert';

import '../core/core.dart';
import '../knowledge/knowledge.dart';

const agendaHelp = '''dai agenda batch DIRECTORY LIMIT
dai agenda calendar DIRECTORY
dai agenda markdown DIRECTORY
dai agenda stats DIRECTORY YYYY-MM-DD
dai agenda plan DIRECTORY
dai agenda tag DIRECTORY NAME
dai agenda due DIRECTORY YYYY-MM-DD
dai agenda list DIRECTORY''';

class AgendaItem {
  final String file, text;
  final int line;
  final bool done;
  final String? due;
  AgendaItem(this.file, this.line, this.text, this.done) : due = deadline(text);
  Json get json => {
    'file': file,
    'line': line,
    'text': text,
    'done': done,
    'due': due,
  };
}

class Agenda {
  final List<AgendaItem> items;
  Agenda._(this.items);
  factory Agenda.open(String path) => Agenda.parse(SourceBook.open(path).texts);
  factory Agenda.parse(Map<String, String> sources) {
    final items = <AgendaItem>[];
    final box = RegExp(r'^ {0,3}[-*+]\s+\[([ xX])\]\s+(.+)$');
    final fence = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');
    for (final entry in sources.entries) {
      String? marker;
      for (final (index, line)
          in const LineSplitter().convert(entry.value).indexed) {
        final code = fence.firstMatch(line);
        if (code != null) {
          final run = code[1]!;
          if (marker == null) {
            marker = run;
          } else if (run.startsWith(marker) && code[2]!.trim().isEmpty) {
            marker = null;
          }
          continue;
        }
        if (marker != null) continue;
        final match = box.firstMatch(line);
        if (match == null) continue;
        final text = match[2]!.trim();
        if (text.isEmpty) continue;
        if (items.length >= 1000 || utf8.encode(text).length > 4096)
          throw FormatException(
            'Expected up to 1000 tasks of at most 4096 bytes each.',
          );
        items.add(AgendaItem(entry.key, index + 1, text, match[1] != ' '));
      }
    }
    return Agenda._(List.unmodifiable(items));
  }
}

String agendaCommand(List<String> args) {
  switch (args) {
    case []:
    case ['--help']:
      return agendaHelp;
    case ['list', final path]:
      return jsonEncode(Agenda.open(path).items.map((i) => i.json).toList());
    case ['due', final path, final day]:
      return jsonEncode(
        Agenda.open(path).through(day).map((i) => i.json).toList(),
      );
    case ['tag', final path, final tag]:
      return jsonEncode(
        Agenda.open(path).tagged(tag).map((i) => i.json).toList(),
      );
    case ['plan', final path]:
      return jsonEncode(
        Agenda.open(path).plan
            .map((i) => {...i.json, 'priority': i.priority})
            .toList(),
      );
    case ['stats', final path, final day]:
      return jsonEncode(Agenda.open(path).stats(day));
    case ['markdown', final path]:
      return Agenda.open(path).markdown();
    case ['calendar', final path]:
      return Agenda.open(path).calendar(DateTime.now());
    case ['batch', final path, final count]:
      return jsonEncode(
        Agenda.open(path).batch(int.tryParse(count, radix: 10) ?? 0),
      );
    default:
      throw FormatException(agendaHelp);
  }
}

String agendaDate(String input) {
  final date = DateTime.tryParse('${input}T00:00:00Z');
  if (!RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(input) ||
      date == null ||
      date.year < 1 ||
      date.toIso8601String().substring(0, 10) != input)
    throw FormatException('Expected a valid YYYY-MM-DD date.');
  return input;
}

String? deadline(String text) {
  final dates = text
      .split(RegExp(r'\s+'))
      .where((t) => t.startsWith('due:'))
      .toList();
  if (dates.length > 1)
    throw FormatException('Multiple deadlines on one task.');
  return dates.isEmpty ? null : agendaDate(dates.single.substring(4));
}

extension AgendaDates on Agenda {
  List<AgendaItem> through(String day) {
    agendaDate(day);
    return items
        .where((i) => !i.done && i.due != null && i.due!.compareTo(day) <= 0)
        .toList();
  }
}

extension AgendaTags on Agenda {
  List<AgendaItem> tagged(String name) {
    if (!RegExp(r'^[\p{L}\p{N}_-]{1,48}$', unicode: true).hasMatch(name))
      throw FormatException('Invalid tag name.');
    final token = '#${name.toLowerCase()}';
    return items
        .where(
          (i) =>
              !i.done &&
              i.text.toLowerCase().split(RegExp(r'\s+')).contains(token),
        )
        .toList();
  }
}

extension AgendaPriority on AgendaItem {
  int get rank {
    final tokens = text.split(RegExp(r'\s+'));
    if (tokens.contains('!high') && tokens.contains('!low'))
      throw FormatException('Conflicting priorities.');
    return tokens.contains('!high')
        ? 0
        : tokens.contains('!low')
        ? 2
        : 1;
  }

  String get priority => ['high', 'normal', 'low'][rank];
}

extension AgendaPlan on Agenda {
  List<AgendaItem> get plan {
    final open = items.where((i) => !i.done).toList();
    final ranks = {for (final item in open) item: item.rank};
    open.sort((a, b) {
      final p = ranks[a]!.compareTo(ranks[b]!);
      if (p != 0) return p;
      final d = (a.due ?? 'z').compareTo(b.due ?? 'z');
      if (d != 0) return d;
      final f = a.file.compareTo(b.file);
      return f != 0 ? f : a.line.compareTo(b.line);
    });
    return open;
  }
}

extension AgendaProgress on Agenda {
  Map<String, int> stats(String day) {
    agendaDate(day);
    final counts = {
      'done': 0,
      'overdue': 0,
      'today': 0,
      'upcoming': 0,
      'undated': 0,
    };
    for (final i in items) {
      final key = i.done
          ? 'done'
          : switch (i.due?.compareTo(day)) {
              null => 'undated',
              0 => 'today',
              < 0 => 'overdue',
              _ => 'upcoming',
            };
      counts[key] = counts[key]! + 1;
    }
    return counts;
  }
}

extension AgendaMarkdown on Agenda {
  String markdown() {
    final open = plan;
    final out = StringBuffer('# Open tasks (${open.length})\n');
    for (final i in open) {
      out.writeln('\n## ${i.priority} · ${i.due ?? "Undated"}\n');
      out.writeln('`${i.file}` · line ${i.line}\n');
      out.writeln('    ${clean(i.text)}');
    }
    return out.toString().trimRight();
  }
}

String escapeIcsText(String value) =>
    clean(value)
        .replaceAll('\\', '\\\\')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,')
        .replaceAll('\t', ' ');

String foldIcsLine(String value) {
  final out = StringBuffer();
  var count = 0;
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    final size = utf8.encode(char).length;
    if (count + size > 75) {
      out.write('\r\n ');
      count = 1;
    }
    out.write(char);
    count += size;
  }
  return out.toString();
}

extension AgendaCalendar on Agenda {
  String calendar(DateTime now) {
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
      'PRODID:-//dai//Offline Agenda//EN',
    ];
    for (final item in items) {
      if (item.done || item.due == null) continue;
      final uid = sha256.convert(
        utf8.encode(jsonEncode([item.file, item.line, item.text])),
      );
      lines.addAll([
        'BEGIN:VEVENT',
        'UID:$uid@dai.invalid',
        'DTSTAMP:$stamp',
        "DTSTART;VALUE=DATE:${item.due!.replaceAll("-", "")}",
        'SUMMARY:' + escapeIcsText(item.text),
        'END:VEVENT',
      ]);
    }
    if (lines.length == 3) throw FormatException('No dated open tasks.');
    return lines.map(foldIcsLine).join('\r\n') + '\r\nEND:VCALENDAR\r\n';
  }
}

extension AgendaPrompts on Agenda {
  Json batch(int limit) {
    if (limit < 1 || limit > 20) throw FormatException('Choose 1 to 20 tasks.');
    final selected = plan.take(limit).toList();
    if (selected.isEmpty) throw FormatException('No open tasks.');
    final data = {
      'schema': 1,
      'rows': [
        for (final (index, item) in selected.indexed)
          {
            'id': 'task_${index + 1}',
            'values': {'task': item.text},
          },
      ],
    };
    if (utf8.encode(jsonEncode(data)).length >= 262144)
      throw FormatException('Choose fewer tasks.');
    return data;
  }
}
