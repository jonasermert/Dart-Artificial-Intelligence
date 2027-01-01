import 'dart:io';

import 'package:eval_dashboard/history.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eval_dashboard/native.dart';

void main() {
  test('reopen, redact, deduplicate, roll back and clear', () {
    final dir = Directory.systemTemp.createTempSync();
    final path = '${dir.path}/test.sqlite';
    final report = {
      'schema': 1,
      'time': '2026-01-01T12:00:00Z',
      'version': 'v1',
      'suite': ['id'],
      'repeat': 1,
      'rows': [
        {
          'id': 'id',
          'attempt': 1,
          'pass': true,
          'output': 'SECRET',
          'task': {'prompt': 'SECRET'},
        },
      ],
    };
    var db = openHistory(path);
    try {
      expect(transact(db, [report, report], false), hasLength(1));
      db.dispose();
      db = openHistory(path);
      expect(transact(db, [], false), hasLength(1));
      expect(
        db.select('SELECT summary FROM reports_v1').single['summary'],
        isNot(contains('SECRET')),
      );
      expect(
        () => transact(db, [
          {...report, 'version': 'v2'},
          {...report, 'schema': 99},
        ], false),
        throwsFormatException,
      );
      expect(transact(db, [], false), hasLength(1));
      expect(transact(db, [], true), isEmpty);
    } finally {
      db.dispose();
      dir.deleteSync(recursive: true);
    }
  });
}
