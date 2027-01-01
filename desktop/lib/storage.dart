part of 'core.dart';

class Store {
  final String home;
  Store(this.home);
  T use<T>(T Function(Database db) work, {bool readOnly = false}) {
    final d = Directory('$home/.dai');
    if (!readOnly) d.createSync(recursive: true);
    if (Platform.isLinux)
      open.overrideFor(
        OperatingSystem.linux,
        () => DynamicLibrary.open('libsqlite3.so.0'),
      );
    final db = sqlite3.open(
      '${d.path}/dai.sqlite',
      mode: readOnly ? OpenMode.readOnly : OpenMode.readWriteCreate,
    );
    try {
      db.execute('PRAGMA busy_timeout=5000');
      if (readOnly) return work(db);
      db.execute(
        'CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY, session TEXT, role TEXT, body TEXT)',
      );
      db.execute('CREATE TABLE IF NOT EXISTS migrated(name TEXT PRIMARY KEY)');
      db.execute(
        'CREATE TABLE IF NOT EXISTS jobs(name TEXT PRIMARY KEY, minutes INTEGER, due INTEGER, prompt TEXT, model TEXT, result TEXT)',
      );
      return work(db);
    } finally {
      db.dispose();
    }
  }

  List<Json> sessions() {
    if (!File('$home/.dai/dai.sqlite').existsSync()) return [];
    return use(
      (db) => db
          .select(
            'SELECT session AS name, COUNT(*) AS messages FROM messages GROUP BY session ORDER BY MAX(id) DESC',
          )
          .map<Json>((r) => Map<String, dynamic>.from(r))
          .toList(),
      readOnly: true,
    );
  }

  List<String> search(String query) => use(
    (db) => db
        .select(
          'SELECT * FROM messages WHERE instr(lower(body),lower(?))>0 ORDER BY id DESC LIMIT 50',
          [query],
        )
        .map((r) => '${r["session"]} · ${r["role"]} · ${r["body"]}')
        .toList(),
  );
}

class Session extends Store {
  final String name;
  Session(this.name, super.home) {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,60}$').hasMatch(name))
      throw FormatException('Ungültiger Sitzungsname');
  }

  /// Copy all stored messages without loading the transcript into memory.
  int forkTo(String destination) {
    final target = Session(destination, home);
    if (target.name == name)
      throw FormatException('Choose a different session name.');
    if (!File('$home/.dai/dai.sqlite').existsSync())
      throw StateError('Session missing or empty.');
    return target._createNew((db) {
      db.execute(
        'INSERT INTO messages(session,role,body) SELECT ?,role,body FROM messages WHERE session=? ORDER BY id',
        [destination, name],
      );
      return db.updatedRows;
    });
  }

  bool _occupied(Database? db) {
    final legacy = '$home/.dai/sessions/$name.json';
    return FileSystemEntity.typeSync(legacy, followLinks: false) !=
            FileSystemEntityType.notFound ||
        (db != null &&
            db.select(
              'SELECT 1 FROM messages WHERE session=? UNION ALL SELECT 1 FROM migrated WHERE name=? LIMIT 1',
              [name, name],
            ).isNotEmpty);
  }

  bool get occupied => File('$home/.dai/dai.sqlite').existsSync()
      ? use(_occupied, readOnly: true)
      : _occupied(null);

  int _createNew(int Function(Database) insert) => use((db) {
    db.execute('BEGIN IMMEDIATE');
    try {
      if (_occupied(db))
        throw StateError('Destination already exists. Choose a new name.');
      final count = insert(db);
      if (count == 0) throw StateError('Session missing or empty.');
      db.execute('INSERT INTO migrated(name) VALUES(?)', [name]);
      db.execute('COMMIT');
      return count;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  });

  List<Json> recent({int limit = 16}) {
    if (limit < 1 || limit > 200)
      throw FormatException('Expected a limit between 1 and 200.');
    if (!File('$home/.dai/dai.sqlite').existsSync()) return [];
    return use((db) => _history(db, limit), readOnly: true);
  }

  List<Json> _history(Database db, int limit) => db
      .select(
        'SELECT role,body AS content FROM messages WHERE session=? ORDER BY id DESC LIMIT ?',
        [name, limit],
      )
      .reversed
      .map<Json>((r) => Map<String, dynamic>.from(r))
      .toList();

  List<Json> load() => use((db) {
    db.execute('BEGIN IMMEDIATE');
    final old = File('$home/.dai/sessions/$name.json');
    if (db.select('SELECT name FROM migrated WHERE name=?', [name]).isEmpty) {
      if (old.existsSync())
        for (final row in jsonDecode(old.readAsStringSync())) {
          db.execute('INSERT INTO messages(session,role,body) VALUES(?,?,?)', [
            name,
            row['role'],
            row['content'],
          ]);
        }
      db.execute('INSERT INTO migrated VALUES(?)', [name]);
    }
    db.execute('COMMIT');
    return _history(db, 16);
  });
  Future<void> save(List<Json> entries) async => use((db) {
    db.execute('BEGIN IMMEDIATE');
    if (entries.isEmpty) {
      db.execute('DELETE FROM messages WHERE session=?', [name]);
    } else {
      for (final m in entries.skip(entries.length - 2)) {
        db.execute('INSERT INTO messages(session,role,body) VALUES(?,?,?)', [
          name,
          m['role'],
          m['content'],
        ]);
      }
    }
    db.execute('COMMIT');
  });
}

extension Knowledge on Agent {
  // Build a fresh in-memory index so removed files cannot appear again.
  Future<String> retrieve(String question) async {
    final terms = RegExp(
      r'[\p{L}\p{N}]{3,}',
      unicode: true,
    ).allMatches(question.toLowerCase()).map((m) => m[0]!).toSet();
    final hits = <({int score, String text})>[];
    int files = 0, visited = 0;
    await for (final e in Directory(
      knowledge!,
    ).list(recursive: true, followLinks: false)) {
      if (++visited > 2000 || files >= 200) break;
      final path = e.path
          .substring(Directory(knowledge!).path.length)
          .replaceFirst(RegExp(r'^/+'), '');
      if (e is! File ||
          !path.split('/').every(allowed) ||
          !RegExp(
            r'\.(md|txt|csv|json|dart|rst)$',
            caseSensitive: false,
          ).hasMatch(path))
        continue;
      try {
        if (await e.length() > 256000) continue;
        final body = await e.readAsString();
        files++;
        for (int i = 0; i < body.length; i += 1000) {
          final chunk = body.substring(i, (i + 1200).clamp(0, body.length));
          final lower = chunk.toLowerCase();
          final score = terms.where(lower.contains).length;
          if (score > 0) hits.add((score: score, text: '[$path @$i] $chunk'));
        }
      } on IOException {
        continue;
      } on FormatException {
        continue;
      }
    }
    hits.sort((a, b) => b.score.compareTo(a.score));
    return hits.isEmpty
        ? 'Keine passenden Textstellen.'
        : hits.take(4).map((h) => h.text).join('\n');
  }
}
