import 'dart:convert';
import 'dart:io';

import 'queue.dart';
import 'review.dart';

Future<void> publish(
  Queue queue,
  int id,
  Set<String> allow,
  bool Function(String) approve, {
  Api? testApi,
}) async {
  final row = queue.db.select(
    "SELECT * FROM work WHERE status='ready' AND id=?",
    [id],
  ).single;
  final job = jsonDecode(row['job']) as Json;
  final result = jsonDecode(row['draft']) as Json;
  final pr = job['kind'] == 'pr';
  if (!allow.contains(job['repo'])) throw StateError('Repository blocked');
  final number = job['number'];
  final path = pr ? '/pulls/$number/reviews' : '/issues/$number/comments';
  final body = <String, dynamic>{
    'body': result['body'],
    if (pr) ...{
      'event': 'COMMENT',
      'commit_id': job['revision'],
      if (result.containsKey('suggestion')) 'comments': [result['suggestion']],
    },
  };
  final preview = const JsonEncoder.withIndent('  ')
      .convert({'repository': job['repo'], 'path': path, 'payload': body});
  if (!approve(preview)) return;
  final api = testApi ?? await apiFor(job, write: true);
  final item = await api(pr ? '/pulls/$number' : '/issues/$number', null);
  if (item['state'] != 'open' ||
      (pr ? item['head']['sha'] : item['updated_at']) != job['revision'])
    throw StateError('Target changed. Generate a fresh draft.');
  if (!queue.transition(id, 'ready', 'sending'))
    throw StateError('Already claimed');
  // On ambiguous network failures leave the job in sending for manual inspection.
  await api(path, body);
  queue.transition(id, 'sending', 'sent');
}

Future<void> manage(Queue q, List<String> args) async {
  switch (args) {
    case ['list']:
      for (final r in q.db.select(
        'SELECT id,job,status FROM work ORDER BY id DESC LIMIT 100',
      )) {
        print('${r["id"]} ${r["status"]} ${r["job"]}');
      }
    case ['show', final id]:
      print(
        q.db.select('SELECT draft FROM work WHERE id=?', [
          int.parse(id),
        ]).single['draft'],
      );
    case ['retry', final id]:
      if (!q.transition(int.parse(id), 'failed', 'queued'))
        throw StateError('Only failed jobs can retry');
    case ['publish', final id]:
      if (!stdin.hasTerminal) throw StateError('Interactive terminal required');
      await publish(
        q,
        int.parse(id),
        requiredEnv('DAI_REPOSITORIES').split(',').map((v) => v.trim()).toSet(),
        (preview) {
          print(
            preview.replaceAll(
              RegExp(r'[\x1b\u202a-\u202e\u2066-\u2069]'),
              '�',
            ),
          );
          stdout.write('Type PUBLISH $id to send this GitHub comment: ');
          return stdin.readLineSync() == 'PUBLISH $id';
        },
      );
    case ['purge', final id]:
      q.db.execute(
        "DELETE FROM work WHERE id=? AND status NOT IN ('running','sending')",
        [int.parse(id)],
      );
    default:
      throw FormatException(
        'serve | list | show ID | publish ID | retry ID | purge ID',
      );
  }
}
