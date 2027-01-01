import 'package:crypto/crypto.dart';

import 'dart:io';

import 'knowledge.dart';
import '../core/core.dart';

import 'dart:convert';

import 'links.dart';

const repairHelp =
    '''dai repair save DIRECTORY PLAN.json PARENT --approve DIGEST
dai repair review DIRECTORY PLAN.json PARENT
dai repair plan DIRECTORY PLAN.json
dai repair preview DIRECTORY ID TARGET
dai repair suggest DIRECTORY ID
dai repair list DIRECTORY
dai repair targets DIRECTORY FILE''';

String repairCommand(List<String> args) {
  switch (args) {
    case []:
    case ['--help']:
      return repairHelp;
    case ['targets', final dir, final file]:
      return jsonEncode(LinkIndex.open(dir).targets(file));
    case ['list', final dir]:
      return jsonEncode(LinkIndex.open(dir).broken);
    case ['suggest', final dir, final id]:
      final index = LinkIndex.open(dir);
      return jsonEncode(index.options(index.issue(repairId(id))));
    case ['preview', final dir, final id, final target]:
      return jsonEncode(LinkIndex.open(dir).propose(repairId(id), target));
    case ['plan', final dir, final plan]:
      return jsonEncode(Repair.open(dir, plan).report);
    case ['review', final dir, final plan, final parent]:
      return jsonEncode(Repair.open(dir, plan).review(parent));
    case [
      'save',
      final dir,
      final plan,
      final parent,
      '--approve',
      final digest,
    ]:
      return jsonEncode(Repair.open(dir, plan).save(parent, digest));
    case [
      'verify',
      final dir,
      final plan,
      final copy,
      '--approve',
      final digest,
    ]:
      return jsonEncode(Repair.open(dir, plan).verify(copy, digest));
    default:
      throw FormatException(repairHelp);
  }
}

extension Destinations on LinkIndex {
  List<String> targets(String file) {
    requireFile(file);
    final path = Uri.encodeComponent(file);
    return [
      path,
      for (final id in headings[file] ?? const <String>{})
        '$path#${Uri.encodeComponent(id)}',
    ];
  }
}

extension RepairLocations on LinkIndex {
  List<Json> get broken {
    final result = <Json>[];
    for (final (i, row) in links.indexed) {
      final reason = problem(row);
      if (reason == null) continue;
      final pos = positions[i];
      result.add({
        'id': result.length + 1,
        ...row,
        'reason': reason,
        'column': pos.column,
        'raw': pos.raw,
      });
    }
    return result;
  }

  Json issue(int id) {
    final all = broken;
    if (id < 1 || id > all.length)
      throw FormatException('Choose a listed issue ID.');
    return all[id - 1];
  }
}

int repairId(String value) => int.tryParse(value, radix: 10) ?? 0;

extension Suggestions on LinkIndex {
  List<String> options(Json row) {
    final fragment = row['reason'] == 'missing-heading';
    final value = (fragment ? row['anchor'] : row['target']) as String;
    final file = row['target'] as String;
    final choices = fragment ? headings[file]! : files;
    Set<String> pairs(String s) {
      final t = '^${s.toLowerCase()}\$';
      return {for (int i = 1; i < t.length; i++) t.substring(i - 1, i + 1)};
    }

    final source = pairs(value);
    final ranked =
        choices.map((name) {
          final grams = pairs(name);
          final similarity =
              2 *
              grams.intersection(source).length /
              (source.length + grams.length);
          return (name, similarity);
        }).toList()..sort((a, b) {
          final score = b.$2.compareTo(a.$2);
          return score != 0 ? score : a.$1.compareTo(b.$1);
        });
    return [
      for (final (name, _) in ranked.take(5))
        if (fragment)
          '${Uri.encodeComponent(file)}#${Uri.encodeComponent(name)}'
        else
          Uri.encodeComponent(name),
    ];
  }
}

extension Propose on LinkIndex {
  Json propose(int id, String destination) {
    final row = issue(id);
    final file = files
        .where((f) => Uri.encodeComponent(f) == destination.split('#').first)
        .firstOrNull;
    if (file == null || !targets(file).contains(destination))
      throw FormatException('Choose an exact destination from targets.');
    return {...row, 'replacement': destination};
  }
}

String replaceLinks(String source, List<Json> edits) {
  final starts = [
    0,
    ...RegExp(r'\r\n|\n|\r').allMatches(source).map((m) => m.end),
  ];
  final output = StringBuffer();
  int last = 0;
  for (final row in edits) {
    final pos = starts[row['line'] - 1] + (row['column'] as int) - 1;
    final raw = row['raw'] as String;
    if (pos < last || !source.startsWith(raw, pos))
      throw FormatException('Link position changed.');
    output
      ..write(source.substring(last, pos))
      ..write(row['replacement']);
    last = pos + raw.length;
  }
  return (output..write(source.substring(last))).toString();
}

class Repair {
  final SourceBook book;
  final List<Json> edits;
  final Map<String, String> output;
  final int remaining;
  Repair._(this.book, this.edits, this.output, this.remaining);
  Json get report => {'edits': edits, 'remaining': remaining};
  factory Repair.open(String dir, String path) =>
      Repair.build(SourceBook.open(dir), readObject(File(path), 16384));
  factory Repair.build(SourceBook book, Json plan) {
    final requests = plan['edits'];
    if (plan.length != 1 ||
        requests is! List ||
        requests.isEmpty ||
        requests.length > 32)
      throw FormatException('Supply 1 to 32 edits.');
    final index = LinkIndex(book.texts);
    final seen = <int>{};
    final edits = <Json>[];
    for (final item in requests) {
      if (item is! Json ||
          item.length != 2 ||
          item['id'] is! int ||
          item['target'] is! String ||
          !seen.add(item['id']))
        throw FormatException(
          'Expected unique integer IDs and string targets.',
        );
      edits.add(index.propose(item['id'], item['target']));
    }
    edits.sort((a, b) => (a['id'] as int).compareTo(b['id']));
    final output = {...book.texts};
    int total = 0;
    for (final file in book.texts.keys) {
      final rows = edits.where((r) => r['file'] == file).toList();
      if (rows.isNotEmpty) output[file] = replaceLinks(output[file]!, rows);
      final size = utf8.encode(output[file]!).length;
      total += size;
      if (size > 262144 || total > 4194304)
        throw FormatException('Result exceeds source limits.');
    }
    final after = LinkIndex(output);
    final delta = after.delta(index);
    if (after.links.length != index.links.length ||
        delta['new'].isNotEmpty ||
        delta['resolved'].length != edits.length)
      throw FormatException('Unexpected link changes.');
    return Repair._(book, edits, output, after.issues.length);
  }
}

String _hash(String text) => sha256.convert(utf8.encode(text)).toString();

extension Approval on Repair {
  Map<String, String> get hashes => output.map((k, v) => MapEntry(k, _hash(v)));
  Json review(String parent) {
    if (FileSystemEntity.typeSync(parent, followLinks: false) !=
        FileSystemEntityType.directory)
      throw FormatException('Choose an existing parent directory.');
    if (book.texts.entries.any((e) => _hash(e.value) != book.hashes[e.key]))
      throw FormatException('Use UTF-8 without byte order marks.');
    final details = {
      'schema': 1,
      'parent': Directory(parent).resolveSymbolicLinksSync(),
      'inputs': book.hashes,
      'outputs': hashes,
      ...report,
    };
    return {...details, 'approval': _hash(jsonEncode(details))};
  }
}

extension CopyRepair on Repair {
  Json save(String parent, String digest) {
    final details = review(parent);
    if (details['approval'] != digest)
      throw FormatException('Review the current plan and destination first.');
    final dir = Directory(details['parent']).createTempSync('dai-repair-');
    try {
      void write(String name, String value) =>
          File('${dir.path}/$name').writeAsStringSync(value, flush: true);
      output.forEach(write);
      write(
        'sources.json',
        jsonEncode({'schema': 1, 'files': output.keys.toList()}),
      );
      write(
        'checksums.json',
        jsonEncode({'schema': 1, 'sources': details['outputs']}),
      );
      verifyCollection(dir.path);
      return {
        'directory': dir.path,
        'remaining': remaining,
        'approval': digest,
      };
    } catch (_) {
      dir.deleteSync(recursive: true);
      rethrow;
    }
  }
}

extension VerifyRepair on Repair {
  Json verify(String path, String digest) {
    final result = verifyCollection(path);
    final actual = SourceBook.open(path);
    final parent = Directory(Directory(path).resolveSymbolicLinksSync()).parent;
    final expected = review(parent.path);
    if (expected['approval'] != digest ||
        jsonEncode(actual.hashes) != jsonEncode(expected['outputs']))
      throw FormatException('Copy differs from approval.');
    return {...result, 'remaining': remaining};
  }
}
