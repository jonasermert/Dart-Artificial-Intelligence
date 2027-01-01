import 'dart:convert';
import 'dart:io';

import '../delivery/autonomous.dart';

const memoryHelp = '''dai memory list OWNER/REPO
dai memory search OWNER/REPO QUERY
dai memory forget OWNER/REPO ID''';

/// Only paths already allowed by discovery may be promoted.
class ProjectMemory {
  final Directory home;
  final File file;
  final DateTime now;
  ProjectMemory._(this.home, this.file, this.now);

  static ProjectMemory? open(
    String repo, {
    String? directory,
    DateTime? clock,
  }) {
    final path = directory ?? Platform.environment['DAI_MEMORY_DIR'];
    if (path == null) return null;
    final home = Directory(path);
    if (!home.isAbsolute ||
        FileSystemEntity.typeSync(path, followLinks: false) !=
            FileSystemEntityType.directory ||
        (home.statSync().mode & 63) != 0)
      throw FormatException(
        'Use an absolute private DAI_MEMORY_DIR (chmod 700)',
      );
    if (!RegExp(r'^[A-Za-z0-9_-]+/[A-Za-z0-9_][A-Za-z0-9_.-]*$')
            .hasMatch(repo) ||
        repo.length > 160)
      throw FormatException('Invalid repository');
    final key = base64Url.encode(utf8.encode(repo.toLowerCase()));
    return ProjectMemory._(
      home,
      File('$path/$key.json'),
      (clock ?? DateTime.now()).toUtc(),
    );
  }

  static Set<String> terms(String text) => RegExp(r'[a-z0-9]{3,48}')
      .allMatches(text.toLowerCase())
      .map((m) => m[0]!)
      .where(
        (t) => !const {
          'the',
          'and',
          'with',
          'for',
          'from',
          'und',
          'add',
          'return',
          'should',
          'when',
          'that',
        }.contains(t),
      )
      .take(24)
      .toSet();
  List<Packet> read() {
    final type = FileSystemEntity.typeSync(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return [];
    if (type != FileSystemEntityType.file || file.lengthSync() > 2097152)
      throw FormatException('Invalid project memory file');
    final rows = jsonDecode(file.readAsStringSync());
    if (rows is! List || rows.length > 100)
      throw FormatException('Invalid project memory');
    final result = <Packet>[];
    for (final r in rows) {
      if (r is! Packet ||
          r['id'] is! String ||
          r['time'] is! String ||
          r['terms'] is! List ||
          r['paths'] is! List ||
          (r['terms'] as List).any((v) => v is! String) ||
          (r['paths'] as List).any(
            (v) => v is! String || !dartPath.hasMatch(v),
          ))
        throw FormatException('Invalid memory record');
      final age = now.difference(DateTime.parse(r['time']));
      if (!age.isNegative && age.inDays < 90) result.add(r);
    }
    return result;
  }

  List<Packet> search(String query) {
    final words = terms(query);
    final hits = <({int score, int rank, Packet row})>[];
    for (final (i, row) in read().indexed) {
      final score = (row['terms'] as List).where(words.contains).length;
      if (score > 0) hits.add((score: score, rank: i, row: row));
    }
    hits.sort(
      (a, b) => a.score == b.score
          ? a.rank.compareTo(b.rank)
          : b.score.compareTo(a.score),
    );
    return hits.map((h) => h.row).toList();
  }

  List<String> recall(Packet issue) => [
    for (final row in search(
      "${issue['title']} ${issue['acceptance']}",
    ).take(3))
      ...(row['paths'] as List).cast<String>(),
  ].toSet().take(6).toList();

  void save(String id, {Packet? entry}) {
    final lock = File('${file.path}.lock')..createSync(exclusive: true);
    try {
      final rows = read()..removeWhere((r) => r['id'] == id);
      if (entry != null) rows.insert(0, entry);
      final staging = home.createTempSync('save-');
      try {
        final temp = File('${staging.path}/records');
        temp.writeAsStringSync(
          jsonEncode(rows.take(100).toList()),
          flush: true,
        );
        if (temp.lengthSync() > 2097152)
          throw StateError('Memory capacity exceeded');
        temp.renameSync(file.path);
      } finally {
        staging.deleteSync(recursive: true);
      }
    } finally {
      lock.deleteSync();
    }
  }

  void remember(
    Packet issue,
    String sha,
    Iterable<String> paths,
    int attempts,
  ) {
    final id = issue['id'] as String;
    final eligible = paths
        .where((p) => dartPath.hasMatch(p) && p.length <= 200)
        .take(16)
        .toList();
    if (eligible.isEmpty) return;
    save(
      id,
      entry: {
        'id': id,
        'time': now.toIso8601String(),
        'base': sha,
        'attempts': attempts,
        'paths': eligible,
        'terms': terms("${issue['title']} ${issue['acceptance']}").toList(),
      },
    );
  }
}

String memoryCommand(List<String> args) {
  if (args.length == 1 && args.first == '--help') return memoryHelp;
  if (args.length < 2) throw FormatException(memoryHelp);
  final memory =
      ProjectMemory.open(args[1]) ??
      (throw StateError('Set DAI_MEMORY_DIR first'));
  switch (args) {
    case ['list', _]:
      return jsonEncode(memory.read());
    case ['search', _, final query]:
      return jsonEncode(memory.search(query));
    case ['forget', _, final id]:
      memory.save(id);
      return jsonEncode({'removedIfPresent': id});
    default:
      throw FormatException(memoryHelp);
  }
}
