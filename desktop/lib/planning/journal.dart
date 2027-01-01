import 'dart:convert';

import 'agenda.dart';
import '../core/core.dart';
import '../knowledge/knowledge.dart';

const journalHelp = '''dai journal batch DIRECTORY LIMIT
dai journal handoff DIRECTORY
dai journal audit DIRECTORY
dai journal actions DIRECTORY
dai journal decisions DIRECTORY FROM TO
dai journal find DIRECTORY TEXT
dai journal show DIRECTORY FILE
dai journal list DIRECTORY''';
const sections = ['Changes', 'Decisions', 'Checks', 'Limits', 'Actions'];

class Note {
  final String section, text;
  final int line;
  Note(this.section, this.text, this.line);
}

class Entry {
  final String file, date, title;
  final List<Note> notes;
  Entry._(this.file, this.date, this.title, this.notes);
  Json get info => {'file': file, 'date': date, 'title': title};
  factory Entry.parse(String file, String source) {
    final lines = const LineSplitter().convert(source);
    final header = RegExp(r'^# (\d{4}-\d\d-\d\d) · (.+)$')
        .firstMatch(lines.firstOrNull ?? '');
    if (header == null || header[2]!.trim().isEmpty)
      throw FormatException('Expected # YYYY-MM-DD · Title in $file.');
    final notes = <Note>[];
    String section = '';
    final seen = <String>{};
    for (int i = 1; i < lines.length; i++) {
      final line = lines[i].trimRight();
      if (line.isEmpty) continue;
      if (line.startsWith('## ')) {
        section = line.substring(3);
        if (!sections.contains(section) || !seen.add(section))
          throw FormatException(
            'Invalid section in $file at line ' + (i + 1).toString(),
          );
        continue;
      }
      if (section.isEmpty ||
          !line.startsWith('- ') ||
          line.length <= 2 ||
          utf8.encode(line).length > 4096 ||
          (section == 'Actions' && !RegExp(r'^- \[[ xX]\] \S').hasMatch(line)))
        throw FormatException(
          'Invalid bullet in $file at line ' + (i + 1).toString(),
        );
      notes.add(Note(section, line.substring(2), i + 1));
    }
    if (notes.isEmpty) throw FormatException('Empty session in $file.');
    return Entry._(
      file,
      agendaDate(header[1]!),
      header[2]!.trim(),
      List.unmodifiable(notes),
    );
  }
}

class Journal {
  final List<Entry> entries;
  Journal._(this.entries);
  factory Journal.open(String dir) => Journal.parse(SourceBook.open(dir).texts);
  factory Journal.parse(Map<String, String> sources) {
    if (sources.isEmpty) throw FormatException('Empty journal.');
    final entries = [
      for (final source in sources.entries)
        Entry.parse(source.key, source.value),
    ];
    entries.sort(
      (a, b) => a.date == b.date
          ? a.file.compareTo(b.file)
          : a.date.compareTo(b.date),
    );
    return Journal._(List.unmodifiable(entries));
  }
}

String journalCommand(List<String> args) {
  switch (args) {
    case []:
    case ['--help']:
      return journalHelp;
    case ['list', final dir]:
      return jsonEncode([for (final e in Journal.open(dir).entries) e.info]);
    case ['show', final dir, final name]:
      return jsonEncode(Journal.open(dir).show(name));
    case ['find', final dir, final query]:
      return jsonEncode(Journal.open(dir).find(query));
    case ['decisions', final dir, final from, final to]:
      return jsonEncode(Journal.open(dir).decisions(from, to));
    case ['actions', final dir]:
      return jsonEncode([
        for (final i in Journal.open(dir).actions.plan)
          {...i.json, 'priority': i.priority},
      ]);
    case ['audit', final dir]:
      return jsonEncode(Journal.open(dir).audit);
    case ['handoff', final dir]:
      return Journal.open(dir).handoff();
    case ['batch', final dir, final limit]:
      return jsonEncode(
        Journal.open(dir).actions.batch(int.tryParse(limit, radix: 10) ?? 0),
      );
    default:
      throw FormatException(journalHelp);
  }
}

extension ReadEntry on Journal {
  Json show(String name) {
    final entry = entries.where((e) => e.file == name).firstOrNull;
    if (entry == null) throw FormatException('Unknown journal entry.');
    return {
      ...entry.info,
      'notes': [
        for (final n in entry.notes)
          {'section': n.section, 'line': n.line, 'text': n.text},
      ],
    };
  }
}

extension SearchNotes on Journal {
  Json find(String text) {
    final query = text.trim().toLowerCase();
    if (query.isEmpty || query.length > 256)
      throw FormatException('Search for 1 to 256 characters.');
    final hits = <Json>[];
    int count = 0;
    for (final e in entries.reversed) {
      for (final n in e.notes) {
        if (!n.text.toLowerCase().contains(query)) continue;
        count++;
        if (hits.length < 50)
          hits.add({
            'file': e.file,
            'line': n.line,
            'section': n.section,
            'text': n.text,
          });
      }
    }
    return {'total': count, 'hits': hits};
  }
}

extension DecisionHistory on Journal {
  List<Json> decisions(String from, String to) {
    if (agendaDate(from).compareTo(agendaDate(to)) > 0)
      throw FormatException('Reversed date range.');
    return [
      for (final e in entries)
        if (e.date.compareTo(from) >= 0 && e.date.compareTo(to) <= 0)
          for (final n in e.notes)
            if (n.section == 'Decisions')
              {
                'date': e.date,
                'file': e.file,
                'line': n.line,
                'decision': n.text,
              },
    ];
  }
}

extension FollowUps on Journal {
  Agenda get actions {
    final sources = <String, String>{};
    for (final e in entries) {
      final lines = List.filled(e.notes.last.line, '');
      for (final n in e.notes) {
        if (n.section == 'Actions') lines[n.line - 1] = '- ' + n.text;
      }
      sources[e.file] = lines.join('\n');
    }
    return Agenda.parse(sources);
  }
}

extension JournalAudit on Journal {
  Json get audit {
    final items = actions.items;
    final done = items.where((i) => i.done).length;
    final gaps = <String, List<String>>{};
    for (final e in entries) {
      final present = e.notes.map((n) => n.section).toSet();
      final missing = sections.where((s) => !present.contains(s)).toList();
      if (missing.isNotEmpty) gaps[e.file] = missing;
    }
    return {
      'sessions': entries.length,
      'open': items.length - done,
      'completed': done,
      'missing': gaps,
    };
  }
}

extension Handoff on Journal {
  String handoff() {
    final latest = entries.last;
    final out = StringBuffer('# Session handoff\n\n');
    out.writeln('    ${latest.date} · ${clean(latest.title)}');
    for (final section in sections.where((s) => s != 'Actions')) {
      final notes = latest.notes.where((n) => n.section == section);
      out.writeln('\n## $section\n');
      if (notes.isEmpty) out.writeln('No entry.');
      for (final n in notes) {
        out.writeln('    ${latest.file}:${n.line}  ${clean(n.text)}');
      }
    }
    final queue = actions.plan;
    out.writeln('\n## Open actions (${queue.length})\n');
    for (final i in queue) {
      out.writeln('    ${i.file}:${i.line}  ${clean(i.text)}');
    }
    return out.toString().trimRight();
  }
}
