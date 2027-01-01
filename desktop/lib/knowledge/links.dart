import 'dart:io';
import 'dart:convert';

import '../core/core.dart';
import 'knowledge.dart';

const linksHelp = '''dai links check DIRECTORY
dai links delta BEFORE AFTER
dai links route DIRECTORY START END
dai links unreachable DIRECTORY START
dai links incoming DIRECTORY FILE
dai links audit DIRECTORY
dai links missing DIRECTORY
dai links index DIRECTORY''';

String linksCommand(List<String> args) {
  switch (args) {
    case []:
    case ['--help']:
      return linksHelp;
    case ['index', final path]:
      return jsonEncode(LinkIndex.open(path).links);
    case ['missing', final dir]:
      return jsonEncode(LinkIndex.open(dir).missing);
    case ['audit', final dir]:
      return jsonEncode(LinkIndex.open(dir).issues);
    case ['incoming', final dir, final file]:
      return jsonEncode(LinkIndex.open(dir).incoming(file));
    case ['unreachable', final dir, final start]:
      return jsonEncode(LinkIndex.open(dir).unreachable(start));
    case ['route', final dir, final start, final end]:
      return jsonEncode(LinkIndex.open(dir).route(start, end));
    case ['delta', final a, final b]:
      return jsonEncode(LinkIndex.open(b).delta(LinkIndex.open(a)));
    case ['check', final dir]:
      final result = LinkIndex.open(dir).summary;
      if (result['broken'] != 0) exitCode = 1;
      return jsonEncode(result);
    default:
      throw FormatException(linksHelp);
  }
}

Iterable<(int, String, String)> _prose(String text) sync* {
  String? fence;
  for (final (i, line) in const LineSplitter().convert(text).indexed) {
    final trimmed = line.trimLeft();
    if (fence != null) {
      if (trimmed.startsWith(fence) &&
          trimmed.split(fence[0]).join().trim().isEmpty)
        fence = null;
      continue;
    }
    final marker = RegExp(r'^`{3,}|^~{3,}').firstMatch(trimmed);
    if (marker != null) {
      fence = marker[0];
      continue;
    }
    if (line.startsWith('    ') || line.startsWith('\t')) continue;
    yield (
      i + 1,
      line,
      line.replaceAllMapped(RegExp(r'`[^`]*`'), (m) => ' ' * (m.end - m.start)),
    );
  }
}

String _decode(String token) {
  try {
    return Uri.decodeComponent(token);
  } on FormatException {
    throw FormatException('Invalid link encoding.');
  } on ArgumentError {
    throw FormatException('Invalid link encoding.');
  }
}

class LinkIndex {
  final List<String> files;
  final positions = <({int column, String raw})>[];
  final links = <Json>[];
  final headings = <String, Set<String>>{};
  factory LinkIndex.open(String path) => LinkIndex(SourceBook.open(path).texts);
  LinkIndex(Map<String, String> sources)
    : files = sources.keys.toList()..sort() {
    final pattern = RegExp(r'(?<!!)(?<!\\)\[[^\[\]\n]*\]\(([^\s()]+)\)');
    for (final file in files) {
      if (!file.toLowerCase().endsWith('.md')) continue;
      final ids = headings[file] = <String>{};
      final next = <String, int>{};
      for (final (line, original, text) in _prose(sources[file]!)) {
        final title = RegExp(r'^ {0,3}#{1,6}\s+(.+)$').firstMatch(original)?[1];
        if (title != null) {
          final base = title
              .toLowerCase()
              .replaceAll(RegExp(r'[^\p{L}\p{N}\s_-]', unicode: true), '')
              .trim()
              .replaceAll(RegExp(r'\s+'), '-');
          if (base.isNotEmpty) {
            var suffix = next[base] ?? 0;
            while (!ids.add(suffix == 0 ? base : '$base-$suffix')) {
              suffix++;
            }
            next[base] = suffix + 1;
          }
        }
        for (final match in pattern.allMatches(text)) {
          final raw = match[1]!;
          if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.\-]*:|^//').hasMatch(raw)) continue;
          if (links.length >= 10000)
            throw FormatException('At most 10000 local links.');
          final split = raw.indexOf('#');
          final path = _decode(split < 0 ? raw : raw.substring(0, split));
          final target = path.startsWith('./') ? path.substring(2) : path;
          positions.add((column: match.end - raw.length, raw: raw));
          links.add({
            'file': file,
            'line': line,
            'target': path.isEmpty ? file : target,
            'anchor': split < 0 ? '' : _decode(raw.substring(split + 1)),
          });
        }
      }
    }
  }
  void requireFile(String file) {
    if (!files.contains(file)) throw FormatException('Choose a listed file.');
  }
}

extension Missing on LinkIndex {
  List<Json> get missing => [
    for (final row in links)
      if (!files.contains(row['target'])) {...row, 'reason': 'missing-file'},
  ];
}

extension LinkAudit on LinkIndex {
  String? problem(Json row) {
    final target = row['target'];
    if (!files.contains(target)) return 'missing-file';
    if (row['anchor'] != '' &&
        headings[target]?.contains(row['anchor']) != true)
      return 'missing-heading';
    return null;
  }

  List<Json> get issues => [
    for (final row in links)
      if (problem(row) case final String reason) {...row, 'reason': reason},
  ];
}

extension Incoming on LinkIndex {
  List<Json> incoming(String file) {
    requireFile(file);
    return [
      for (final r in links)
        if (r['target'] == file && r['file'] != file)
          {...r, 'reason': problem(r)},
    ];
  }
}

extension Navigation on LinkIndex {
  Map<String, String?> parents(String start) {
    requireFile(start);
    final edges = <String, List<String>>{};
    for (final row in links) {
      if (problem(row) == null) (edges[row['file']] ??= []).add(row['target']);
    }
    final seen = <String, String?>{start: null};
    final queue = [start];
    for (int i = 0; i < queue.length; i++) {
      final file = queue[i];
      for (final neighbor in edges[file] ?? const <String>[]) {
        if (seen.containsKey(neighbor)) continue;
        seen[neighbor] = file;
        queue.add(neighbor);
      }
    }
    return seen;
  }

  List<String> unreachable(String start) {
    final seen = parents(start);
    return files.where((f) => !seen.containsKey(f)).toList();
  }
}

extension Routes on LinkIndex {
  List<String> route(String start, String end) {
    requireFile(end);
    final seen = parents(start);
    if (!seen.containsKey(end)) return [];
    final path = <String>[];
    for (String? f = end; f != null; f = seen[f]) {
      path.add(f);
    }
    return path.reversed.toList();
  }
}

extension Regression on LinkIndex {
  Json delta(LinkIndex old) {
    String key(Json r) =>
        jsonEncode([r['file'], r['target'], r['anchor'], r['reason']]);
    final prior = <String, List<Json>>{};
    for (final issue in old.issues) {
      (prior[key(issue)] ??= []).add(issue);
    }
    final added = <Json>[], kept = <Json>[];
    for (final issue in issues) {
      final bucket = prior[key(issue)];
      if (bucket == null || bucket.isEmpty) {
        added.add(issue);
      } else {
        bucket.removeLast();
        kept.add(issue);
      }
    }
    return {
      'new': added,
      'persistent': kept,
      'resolved': prior.values.expand((e) => e).toList(),
    };
  }
}

extension LinkSummary on LinkIndex {
  Json get summary {
    final failures = issues;
    return {
      'files': files.length,
      'links': links.length,
      'broken': failures.length,
      'locations': [
        for (final row in failures)
          {
            'fileIndex': files.indexOf(row['file']) + 1,
            'line': row['line'],
            'reason': row['reason'],
          },
      ],
    };
  }
}
