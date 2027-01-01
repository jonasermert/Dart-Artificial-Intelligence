import 'dart:convert';
import 'dart:io';
import 'dart:ffi' show DynamicLibrary;

import 'package:crypto/crypto.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

import 'review.dart';

bool validSignature(String secret, List<int> bytes, String? signature) {
  if (secret.isEmpty || signature == null || signature.length != 71)
    return false;
  final expected = 'sha256=${Hmac(sha256, utf8.encode(secret)).convert(bytes)}';
  int difference = 0;
  for (var i = 0; i < expected.length; i++) {
    difference |= signature.codeUnitAt(i) ^ expected.codeUnitAt(i);
  }
  return difference == 0;
}

class Queue {
  final Database db;
  factory Queue(String path) {
    if (Platform.isLinux)
      open.overrideFor(
        OperatingSystem.linux,
        () => DynamicLibrary.open('libsqlite3.so.0'),
      );
    return Queue._(sqlite3.open(path));
  }
  Queue._(this.db) {
    db.execute('PRAGMA busy_timeout=5000');
    db.execute(
      'CREATE TABLE IF NOT EXISTS work(id INTEGER PRIMARY KEY, digest TEXT UNIQUE, job TEXT, status TEXT, draft TEXT, created INTEGER)',
    );
  }
  int enqueue(String event, List<int> bytes, Set<String> allow) {
    final data = jsonDecode(utf8.decode(bytes));
    if (event == 'ping') return 200;
    final pr = event == 'pull_request';
    if (!pr && event != 'issues') return 204;
    final action = data['action'];
    if (!(pr
            ? ['opened', 'reopened', 'synchronize', 'ready_for_review']
            : ['opened', 'reopened', 'edited'])
        .contains(action))
      return 204;
    final repo = data['repository']['full_name'] as String;
    if (!allow.contains(repo) ||
        !RegExp(r'^[\w-]+/[A-Za-z0-9_][\w.-]*$').hasMatch(repo))
      return 403;
    final item = data[pr ? 'pull_request' : 'issue'];
    if (item['draft'] == true || item['pull_request'] != null) return 204;
    final revision = (pr ? item['head']['sha'] : item['updated_at']) as String;
    final job = {
      'repo': repo,
      'repoId': data['repository']['id'] as int,
      'installation': data['installation']['id'] as int,
      'kind': pr ? 'pr' : 'issue',
      'number': item['number'] as int,
      'revision': revision,
    };
    final encoded = jsonEncode(job);
    db.execute("INSERT OR IGNORE INTO work VALUES(NULL,?,?,'queued',NULL,?)", [
      sha256.convert(utf8.encode(encoded)).toString(),
      encoded,
      DateTime.now().millisecondsSinceEpoch,
    ]);
    return db.updatedRows == 1 ? 202 : 204;
  }

  Future<bool> process(Future<Json> Function(Json) analyze) async {
    final rows = db.select(
      "SELECT id,job FROM work WHERE status='queued' ORDER BY id LIMIT 1",
    );
    if (rows.isEmpty) return false;
    final row = rows.first;
    final id = row['id'];
    if (!transition(id, 'queued', 'running')) return false;
    try {
      final result = await analyze(jsonDecode(row['job']));
      db.execute(
        "UPDATE work SET status='ready',draft=? WHERE id=? AND status='running'",
        [jsonEncode(result), id],
      );
    } catch (e) {
      transition(id, 'running', 'failed');
      stderr.writeln('Analysis $id failed (${e.runtimeType})');
    }
    return true;
  }

  bool transition(int id, String from, String to) {
    db.execute('UPDATE work SET status=? WHERE id=? AND status=?', [
      to,
      id,
      from,
    ]);
    return db.updatedRows == 1;
  }
}

Future<void> receive(
  HttpRequest req,
  Queue queue,
  String secret,
  Set<String> allow,
) async {
  try {
    if (req.method != 'POST' || req.uri.path != '/webhook') {
      req.response.statusCode = 404;
      return;
    }
    final bytes = <int>[];
    await for (final block in req.timeout(const Duration(seconds: 8))) {
      if (bytes.length + block.length > 2000000) {
        req.response.statusCode = 413;
        return;
      }
      bytes.addAll(block);
    }
    if (!validSignature(
      secret,
      bytes,
      req.headers.value('X-Hub-Signature-256'),
    )) {
      req.response.statusCode = 401;
      return;
    }
    req.response.statusCode = queue.enqueue(
      req.headers.value('X-GitHub-Event') ?? '',
      bytes,
      allow,
    );
  } on SqliteException {
    req.response.statusCode = 503;
  } catch (_) {
    req.response.statusCode = 400;
  } finally {
    await req.response.close();
  }
}
