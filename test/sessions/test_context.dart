import 'dart:io';

import '../../agent.dart';
import '../../cli/sessions.dart';

void check(bool ok) {
  if (!ok) throw StateError('context mismatch');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  try {
    final session = Session('pilot', dir.path);
    for (int i = 1; i <= 9; i++) {
      await session.save([
        {'role': 'user', 'content': 'question $i'},
        {'role': 'assistant', 'content': 'reply $i'},
      ]);
    }
    final agent = Agent(null, 'test', false)..session = session;
    agent.history.addAll(session.load());
    check(agent.contextMessages.length == 16);
    agent.contextTurns = parseTurns('1');
    check(previewContext(agent) == 'user> question 9\nassistant> reply 9');
    await agent.run(
      'next',
      backend: (m) async {
        check(
          m.length == 4 &&
              m[1]['content'] == 'question 9' &&
              m[2]['content'] == 'reply 9',
        );
        return {'role': 'assistant', 'content': 'ok'};
      },
    );
    agent.contextTurns = parseTurns('0');
    check(
      agent.contextMessages.isEmpty &&
          !previewContext(agent).contains('question'),
    );
    await agent.run(
      'fresh',
      backend: (m) async {
        check(
          m.length == 2 &&
              m.first['role'] == 'system' &&
              m.last['content'] == 'fresh',
        );
        return {'role': 'assistant', 'content': 'done'};
      },
    );
    final saved = session.recent(limit: 100);
    check(
      saved.length == 22 &&
          saved.first['content'] == 'question 1' &&
          saved.last['content'] == 'done',
    );
    check(agent.selectContext(2).first['content'] == 'next');
    for (final value in ['9', '-1', '1.5', '']) {
      try {
        parseTurns(value);
        throw StateError('bad input accepted');
      } on FormatException {
        continue;
      }
    }
    print('Context selection passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
