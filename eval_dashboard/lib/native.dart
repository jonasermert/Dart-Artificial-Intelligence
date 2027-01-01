import 'dart:ffi' show DynamicLibrary;

import 'package:sqlite3/open.dart';

import 'dart:io';

import 'package:dart_evals/dart_evals.dart';
import 'package:sqlite3/sqlite3.dart';

import 'history.dart';

Database openHistory(String path) {
  if (Platform.isLinux)
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open("libsqlite3.so.0"),
    );
  return sqlite3.open(path);
}

Future<List<Data>> persist(List<Data> batch, bool clear) async {
  final dir = Directory('${Platform.environment['HOME']!}/.dai')
    ..createSync(recursive: true);
  final db = openHistory('${dir.path}/eval_history.sqlite');
  try {
    return transact(db, batch, clear);
  } finally {
    db.dispose();
  }
}
