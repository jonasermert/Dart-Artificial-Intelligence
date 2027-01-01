import 'dart:convert';

import 'package:dart_evals/dart_evals.dart';
import 'package:sqlite3/common.dart';

typedef History = Future<List<Data>> Function(List<Data> batch, bool clear);

/// Whitelist fields before persistence. Never store original task or output.
Data compactReport(Data d) {
  final rows = entries(d);
  final ids = (d['suite'] as List).cast<String>();
  if (ids.toSet().length != ids.length || ids.any((id) => id.trim().isEmpty))
    throw const FormatException('Invalid IDs');
  return {
    'schema': 1,
    'time': DateTime.parse(d['time']).toUtc().toIso8601String(),
    'version': d['version'],
    'suite': ids,
    'repeat': d['repeat'],
    'rows': [
      for (final r in rows)
        <String, dynamic>{
          'id': r['id'],
          'attempt': r['attempt'],
          'pass': r['pass'],
          if (r.containsKey('error')) 'error': true,
        },
    ],
  };
}

List<Data> transact(CommonDatabase db, List<Data> batch, bool clear) {
  db.execute('BEGIN IMMEDIATE');
  try {
    db.execute(
      'CREATE TABLE IF NOT EXISTS reports_v1 (id INTEGER PRIMARY KEY, summary TEXT NOT NULL UNIQUE)',
    );
    if (clear) db.execute('DELETE FROM reports_v1');
    for (final item in batch) {
      db.execute(
        'INSERT INTO reports_v1(summary) VALUES(?) ON CONFLICT(summary) DO NOTHING',
        [jsonEncode(compactReport(item))],
      );
    }
    final reports = db
        .select('SELECT summary FROM reports_v1 ORDER BY id')
        .map((r) => compactReport(jsonDecode(r['summary'])))
        .toList();
    reports.sort(
      (a, b) => DateTime.parse(a['time']).compareTo(DateTime.parse(b['time'])),
    );
    db.execute('COMMIT');
    return reports;
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}
