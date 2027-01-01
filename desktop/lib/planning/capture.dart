import 'package:crypto/crypto.dart';

import 'dart:io';

import '../knowledge/knowledge.dart';
import 'planner.dart';

import 'dart:convert';

import 'agenda.dart';
import '../core/core.dart';
import 'journal.dart';

const captureHelp = '''dai capture review DIRECTORY
dai capture verify DIRECTORY DIGEST
dai capture plan FILE BASE\ndai capture extend FILE BASE PARENT --approve DIGEST
dai capture save FILE PARENT --approve DIGEST
dai capture plan FILE
dai capture mask FILE
dai capture scan FILE
dai capture validate FILE
dai capture template YYYY-MM-DD TITLE''';
String draftTemplate(String date, String title) {
  final name = title.trim();
  if (name.isEmpty ||
      utf8.encode(name).length > 160 ||
      clean(title) != title ||
      RegExp(r'[\r\n\t\u2028\u2029]').hasMatch(title))
    throw FormatException('Use a single-line title of 1 to 160 bytes.');
  return [
    '# ' + agendaDate(date) + ' · ' + name,
    for (final section in sections)
      '\n## $section\n- ' + (section == 'Actions' ? '[ ] ' : '') + '<replace>',
  ].join('\n');
}

String captureCommand(List<String> args) {
  switch (args) {
    case []:
    case ['--help']:
      return captureHelp;
    case ['template', final date, final name]:
      return draftTemplate(date, name);
    case ['validate', final file]:
      return jsonEncode(Draft.open(file).summary);
    case ['scan', final file]:
      return jsonEncode(privacyFindings(Draft.open(file).source));
    case ['mask', final file]:
      return Draft.open(file).masked();
    case ['plan', final file]:
      return jsonEncode(CapturePlan.single(Draft.open(file)).report);
    case ['save', final file, final parent, '--approve', final approval]:
      return jsonEncode(
        CapturePlan.single(Draft.open(file)).save(parent, approval),
      );
    case ['plan', final file, final base]:
      return jsonEncode(extendJournal(Draft.open(file), base).report);
    case [
      'extend',
      final file,
      final base,
      final parent,
      '--approve',
      final approval,
    ]:
      return jsonEncode(
        extendJournal(Draft.open(file), base).save(parent, approval),
      );
    case ['verify', final dir, final digest]:
      return jsonEncode(verifyCapture(dir, digest));
    case ['review', final dir]:
      return reviewPrivacy(dir);
    default:
      throw FormatException(captureHelp);
  }
}

class Draft {
  final String source;
  final Entry entry;
  final Json summary;
  Draft._(this.source, this.entry, this.summary);
  factory Draft.open(String path) =>
      Draft.parse(utf8.decode(readBounded(File(path), 262144)));
  factory Draft.parse(String input) {
    final text = input.replaceAll('\r\n', '\n');
    if (utf8.encode(text).length > 262144 ||
        text.contains('<replace>') ||
        clean(text) != text ||
        RegExp(r'[\r\t\u2028\u2029]').hasMatch(text))
      throw FormatException(
        'Check draft size, control characters and unfinished fields.',
      );
    final j = Journal.parse({'draft.md': text});
    final entry = j.entries.single;
    if (utf8.encode(entry.title).length > 160 || j.audit['missing'].isNotEmpty)
      throw FormatException(
        'Complete every section and keep the title within 160 bytes.',
      );
    final tasks = j.actions;
    for (final item in tasks.items) {
      item.rank;
      item.minutes;
    }
    return Draft._(text, entry, {
      'date': entry.date,
      'records': entry.notes.length,
      'open': tasks.plan.length,
      'minutes': tasks.effort['minutes'],
    });
  }
}

final _patterns = <String, RegExp>{
  'email': RegExp(r'[\w.+-]{1,80}@[\w.-]{1,150}\.[A-Za-z]{2,}'),
  'home': RegExp(
    r'(?:/(?:home|Users)/|[A-Za-z]:[\\/]Users[\\/])',
    caseSensitive: false,
  ),
  'credential': RegExp(
    r'\b(?:(?:api[_-]?key|password|passwd|secret|token|authorization)\s*[:=]\s*\S|bearer\s+\S|(?:gh[pousr]_|github_pat_|sk-)[a-zA-Z0-9_-]{8,}|-----BEGIN [A-Z ]*PRIVATE KEY-----)',
    caseSensitive: false,
  ),
  'url': RegExp(r'https?://', caseSensitive: false),
};
List<Json> privacyFindings(String source) => [
  for (final (index, line) in const LineSplitter().convert(source).indexed)
    for (final rule in _patterns.entries)
      if (rule.value.hasMatch(line)) {'line': index + 1, 'category': rule.key},
];

extension MaskDraft on Draft {
  String masked() {
    final lines = const LineSplitter().convert(source).toList();
    final flagged = privacyFindings(source)
        .map((f) => f['line'] as int)
        .toSet();
    if (flagged.contains(1)) lines.first = '# ' + entry.date + ' · [withheld]';
    for (final n in entry.notes.where((n) => flagged.contains(n.line))) {
      final prefix = n.section == 'Actions' ? n.text.substring(0, 4) : '';
      lines[n.line - 1] = '- ' + prefix + '[withheld]';
    }
    return Draft.parse(lines.join('\n')).source;
  }
}

String _digest(Map<String, String> hashes) => sha256
    .convert(utf8.encode(jsonEncode({'schema': 1, 'sources': hashes})))
    .toString();

class CapturePlan {
  final Map<String, String> _sources;
  final String name;
  CapturePlan._(this.name, Map<String, String> sources)
    : _sources = Map.unmodifiable(sources);
  factory CapturePlan.single(Draft draft) {
    final name = draft.entry.date + '-01-session.md';
    return CapturePlan._(name, {name: draft.source});
  }
  Map<String, String> get _hashes => _sources.map(
    (key, value) =>
        MapEntry(key, sha256.convert(utf8.encode(value)).toString()),
  );
  String get digest => _digest(_hashes);
  int get flagged =>
      _sources.values.fold<int>(0, (n, s) => n + privacyFindings(s).length);
  Json get report => {
    'entry': name,
    'files': _sources.length,
    'findings': flagged,
    'approval': digest,
  };
}

extension SaveCapture on CapturePlan {
  Json save(String parent, String approval) {
    if (approval != digest)
      throw FormatException('Content changed. Review the current plan.');
    if (flagged > 0)
      throw FormatException('Resolve privacy findings before saving.');
    if (FileSystemEntity.typeSync(parent, followLinks: false) !=
        FileSystemEntityType.directory)
      throw FormatException('Choose an existing parent directory.');
    final dir = Directory(parent).createTempSync('dai-journal-');
    try {
      void write(String name, String value) =>
          File('${dir.path}/$name').writeAsStringSync(value, flush: true);
      _sources.forEach(write);
      write(
        'sources.json',
        jsonEncode({'schema': 1, 'files': _sources.keys.toList()}),
      );
      write('checksums.json', jsonEncode({'schema': 1, 'sources': _hashes}));
      verifyCollection(dir.path);
      final journal = Journal.open(dir.path);
      return {
        'directory': dir.path,
        'digest': digest,
        'sessions': journal.entries.length,
      };
    } catch (_) {
      dir.deleteSync(recursive: true);
      rethrow;
    }
  }
}

CapturePlan extendJournal(Draft draft, String base) {
  final book = SourceBook.open(base);
  if (book.texts.length >= 64) throw FormatException('Journal is full.');
  final sources = {...book.texts};
  final names = sources.keys.map((s) => s.toLowerCase()).toSet();
  int index = 1;
  String name;
  do {
    name =
        draft.entry.date +
        '-' +
        index.toString().padLeft(2, '0') +
        '-session.md';
    index++;
  } while (names.contains(name));
  sources[name] = draft.source;
  final result = CapturePlan._(name, sources);
  final hashes = result._hashes;
  if (book.hashes.entries.any((e) => hashes[e.key] != e.value))
    throw FormatException('Use UTF-8 files without a byte order mark.');
  if (sources.values.fold<int>(0, (n, s) => n + utf8.encode(s).length) >
      4194304)
    throw FormatException('Journal exceeds 4 MiB.');
  Journal.parse(sources).actions.plan;
  return result;
}

Json verifyCapture(String dir, String expected) {
  final report = verifyCollection(dir);
  final book = SourceBook.open(dir);
  if (_digest(book.hashes) != expected)
    throw FormatException('Unexpected journal digest.');
  final journal = Journal.parse(book.texts);
  journal.actions.plan;
  return {...report, 'sessions': journal.entries.length};
}

String reviewPrivacy(String dir) {
  final book = SourceBook.open(dir);
  Journal.parse(book.texts);
  final rows = <String>[];
  for (final (index, source) in book.texts.values.indexed) {
    for (final finding in privacyFindings(source)) {
      rows.add(
        "Source ${index + 1} · line ${finding['line']} · ${finding['category']}",
      );
    }
  }
  return [
    'Potential findings (${rows.length})',
    'Source numbers follow sources.json. Review manually before sharing.',
    ...rows.take(100),
    if (rows.length > 100) 'Showing the first 100 findings.',
  ].join('\n');
}
