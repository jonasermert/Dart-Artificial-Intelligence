import 'dart:js_interop';

import 'package:dart_evals/dart_evals.dart';
import 'package:sqlite3/wasm.dart';
import 'package:web/web.dart' as web;

import 'history.dart';

final _engine = WasmSqlite3.loadFromUrl(Uri.base.resolve('sqlite3.wasm'));

Future<List<Data>> persist(List<Data> batch, bool clear) async {
  final engine = await _engine;
  late List<Data> result;
  // Reload under the same cross-tab lock as the write to avoid stale snapshots.
  Future<JSAny?> update(JSAny? lock) async {
    final fs = await IndexedDbFileSystem.open(dbName: 'dai-evals-v1');
    try {
      engine.registerVirtualFileSystem(fs, makeDefault: true);
      try {
        final db = engine.open('/history.sqlite');
        try {
          result = transact(db, batch, clear);
        } finally {
          db.dispose();
        }
        await fs.flush();
      } finally {
        engine.unregisterVirtualFileSystem(fs);
      }
    } finally {
      await fs.close();
    }
    return null;
  }

  await web.window.navigator.locks
      .request('dai-evals-v1', ((JSAny? lock) => update(lock).toJS).toJS)
      .toDart;
  return result;
}
