import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

import '../desktop/lib/core/core.dart';

const stateHelp = '''dai state backup PARENT
dai state verify FOLDER
dai state restore FOLDER --apply''';
const _limit = 64 * 1024 * 1024;
const _fields = {
  'messages': 'id,session,role,body',
  'migrated': 'name',
  'jobs': 'name,minutes,due,prompt,model,result',
};

void _integrity(Database db) {
  if (db.select('PRAGMA integrity_check').single.values.single != 'ok') {
    throw StateError('Database integrity check failed.');
  }
}

Json _snapshot(Database db) {
  _integrity(db);
  return {
    'schema': 1,
    for (final e in _fields.entries)
      e.key: db
          .select('SELECT ${e.value} FROM ${e.key} ORDER BY 1')
          .map((r) => r.values.toList())
          .toList(),
  };
}

void _validate(dynamic data) {
  bool name(String value) => RegExp(r'^[A-Za-z0-9_-]{1,60}$').hasMatch(value);
  if (data is! Json ||
      data.length != 4 ||
      data['schema'] is! int ||
      data['schema'] != 1)
    throw FormatException('Unsupported snapshot.');
  for (final table in _fields.keys) {
    final rows = data[table];
    if (rows is! List) throw FormatException('Missing table.');
    final keys = <Object>{};
    for (final row in rows) {
      final valid = switch ((table, row)) {
        (
          'messages',
          [int id, String session, 'user' || 'assistant', String _],
        ) =>
          id > 0 && name(session),
        ('migrated', [String key]) => name(key),
        (
          'jobs',
          [
            String key,
            int minutes,
            int due,
            String task,
            String model,
            String _,
          ],
        ) =>
          name(key) &&
              minutes >= 1 &&
              minutes <= 525600 &&
              due >= 0 &&
              due <= 8640000000000000 &&
              task.trim().isNotEmpty &&
              model.isNotEmpty,
        _ => false,
      };
      if (!valid || !keys.add(row.first))
        throw FormatException('Invalid or duplicate snapshot entry.');
    }
  }
}

List<int> _read(File file, int limit) {
  if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
      FileSystemEntityType.file)
    throw FormatException('Expected regular snapshot files.');
  final input = file.openSync();
  try {
    final bytes = input.readSync(limit + 1);
    if (bytes.length > limit)
      throw FormatException('Snapshot file exceeds size limit.');
    return bytes;
  } finally {
    input.closeSync();
  }
}

Json _load(String path) {
  final bytes = _read(File('$path/state.json'), _limit);
  final expected = ascii.decode(_read(File('$path/sha256'), 65)).trim();
  if (sha256.convert(bytes).toString() != expected)
    throw FormatException('Snapshot checksum mismatch.');
  final data = jsonDecode(utf8.decode(bytes));
  _validate(data);
  return data;
}

String stateCommand(String home, List<String> args) {
  final store = Store(home);
  switch (args) {
    case ['backup', final parent]:
      final data = store.use((db) {
        db.execute('BEGIN');
        final snapshot = _snapshot(db);
        db.execute('COMMIT');
        return snapshot;
      }, readOnly: true);
      _validate(data);
      final bytes = utf8.encode(jsonEncode(data));
      if (bytes.length > _limit) throw StateError('Snapshot exceeds 64 MiB.');
      final dir = Directory(parent).createTempSync('dai-state-');
      try {
        File('${dir.path}/state.json').writeAsBytesSync(bytes, flush: true);
        File('${dir.path}/sha256')
            .writeAsStringSync(sha256.convert(bytes).toString(), flush: true);
        _load(dir.path);
        return dir.path;
      } catch (_) {
        dir.deleteSync(recursive: true);
        rethrow;
      }
    case ['verify', final path]:
      final data = _load(path);
      return jsonEncode({
        for (final table in _fields.keys) table: data[table].length,
      });
    case ['restore', final path, '--apply']:
      final data = _load(path);
      if (Directory('$home/.dai/sessions').existsSync())
        throw StateError('Legacy sessions present. Use a fresh volume.');
      store.use((db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          for (final entry in _fields.entries) {
            final table = entry.key;
            if (db.select('SELECT 1 FROM $table LIMIT 1').isNotEmpty)
              throw StateError('Use an empty deployment.');
            final marks = entry.value.split(',').map((_) => '?').join(',');
            final stmt = db.prepare(
              'INSERT INTO $table (${entry.value}) VALUES ($marks)',
            );
            try {
              for (final row in data[table]) {
                stmt.execute(row);
              }
            } finally {
              stmt.dispose();
            }
          }
          if (jsonEncode(_snapshot(db)) != jsonEncode(data))
            throw StateError('Restored data mismatch.');
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
      });
      return 'Restored and verified.';
    default:
      throw FormatException(stateHelp);
  }
}
