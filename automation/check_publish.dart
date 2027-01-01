import 'dart:convert';

import 'queue.dart';
import 'review.dart';
import 'publish.dart';
import 'check_review.dart' show check;

Future<void> main() async {
  final q = Queue(':memory:');
  try {
    final job = {
      'repo': 'org/project',
      'kind': 'pr',
      'number': 8,
      'revision': 'abc',
    };
    q.db.execute("INSERT INTO work VALUES(1,'id',?,'ready',?,0)", [
      jsonEncode(job),
      jsonEncode({
        'body': 'Demo',
        'suggestion': {
          'path': 'a.dart',
          'line': 4,
          'side': 'RIGHT',
          'body': 'example',
        },
      }),
    ]);
    int posted = 0;
    var head = 'changed';
    Future<dynamic> api(String path, Json? body) async {
      if (body == null)
        return {
          'state': 'open',
          'head': {'sha': head},
        };
      check(
        path == '/pulls/8/reviews' &&
            body['event'] == 'COMMENT' &&
            body['comments'][0]['line'] == 4,
      );
      posted++;
      return {};
    }

    Future<void> run(bool ok) =>
        publish(q, 1, {'org/project'}, (s) => ok, testApi: api);
    await run(false);
    try {
      await run(true);
    } on StateError catch (e) {
      check(e.message.startsWith('Target changed'));
    }
    check(posted == 0);
    head = 'abc';
    await run(true);
    check(
      posted == 1 &&
          q.db.select('SELECT status FROM work').single['status'] == 'sent',
    );
    print('Approval tests passed');
  } finally {
    q.db.dispose();
  }
}
