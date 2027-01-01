part of 'core.dart';

/// Plaintext, single-session interchange. No model or tool instructions.
final class SessionArchive {
  static const maxBytes = 8 * 1024 * 1024;
  static const maxMessages = 10000;
  final List<Json> _rows;
  int get count => _rows.length;
  SessionArchive._(this._rows);

  static SessionArchive _validate(dynamic data) {
    if (data is! Json ||
        data.length != 2 ||
        data['schema'] is! int ||
        data['schema'] != 1 ||
        data['messages'] is! List) {
      throw FormatException('Unsupported session archive.');
    }
    final rows = data['messages'] as List;
    if (rows.isEmpty || rows.length > maxMessages || rows.length.isOdd)
      throw FormatException('Expected complete turns.');
    for (final (index, row) in rows.indexed) {
      if (row is! Json ||
          row.length != 2 ||
          row['role'] != (index.isEven ? 'user' : 'assistant') ||
          row['content'] is! String) {
        throw FormatException('Invalid conversation entry.');
      }
    }
    return SessionArchive._(rows.cast<Json>());
  }

  static SessionArchive read(Directory folder) {
    final file = File('${folder.path}/session.json');
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.file)
      throw FormatException('Expected a regular session.json file.');
    final input = file.openSync();
    try {
      final bytes = input.readSync(maxBytes + 1);
      if (bytes.length > maxBytes)
        throw FormatException('Archive exceeds 8 MiB.');
      try {
        return _validate(jsonDecode(utf8.decode(bytes)));
      } on FormatException {
        throw FormatException(
          'Invalid archive. Expected schema 1 and complete message pairs.',
        );
      }
    } finally {
      input.closeSync();
    }
  }

  static Directory export(Session source, Directory parent) {
    if (!File('${source.home}/.dai/dai.sqlite').existsSync())
      throw StateError('No saved chats.');
    final rows = source.use((db) {
      db.execute('BEGIN');
      final size = db.select(
        'SELECT COUNT(*) AS n, SUM(length(CAST(body AS BLOB))) AS bytes FROM messages WHERE session=?',
        [source.name],
      ).single;
      if (size['n'] == 0) throw StateError('Session missing or empty.');
      if (size['n'] > maxMessages || size['bytes'] > maxBytes)
        throw StateError('Session exceeds archive limits.');
      final entries = source._history(db, maxMessages);
      db.execute('COMMIT');
      return entries;
    }, readOnly: true);
    final data = {'schema': 1, 'messages': rows};
    _validate(data);
    final bytes = utf8.encode(jsonEncode(data));
    if (bytes.length > maxBytes) throw StateError('Archive exceeds 8 MiB.');
    final folder = parent.createTempSync('dai-backup-');
    try {
      File('${folder.path}/session.json').writeAsBytesSync(bytes, flush: true);
      return folder;
    } catch (_) {
      folder.deleteSync(recursive: true);
      rethrow;
    }
  }

  int restore(Session target) => target._createNew((db) {
    final insert = db.prepare(
      'INSERT INTO messages(session,role,body) VALUES(?,?,?)',
    );
    try {
      for (final row in _rows) {
        insert.execute([target.name, row['role'], row['content']]);
      }
    } finally {
      insert.dispose();
    }
    return count;
  });
}
