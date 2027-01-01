import 'dart:convert';
import 'dart:io';

import '../../agent.dart';
import '../../cli/sessions.dart';

void check(bool value) {
  if (!value) throw StateError('Unexpected session result');
}

void rejects(void Function() run) {
  try {
    run();
  } on FormatException {
    return;
  } on StateError {
    return;
  }
  throw StateError('Expected rejection');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  try {
    final home = dir.path;
    String run(String args) => sessionCommand(home, args.split(' '));
    check(run('list --json') == '[]');
    rejects(() => run('show missing'));
    check(dir.listSync().isEmpty);
    final a = Session('one', home);
    final b = Session('two', home);
    await b.save([
      {'role': 'user', 'content': 'private'},
      {'role': 'assistant', 'content': 'reply'},
    ]);
    for (int i = 1; i <= 10; i++) {
      await a.save([
        {'role': 'user', 'content': 'q$i'},
        {'role': 'assistant', 'content': 'answer $i\nü\u001b'},
      ]);
    }
    final listing = jsonDecode(run('list --json'));
    check(
      listing.length == 2 &&
          listing.first['name'] == 'one' &&
          listing.first['messages'] == 20,
    );
    check(
      !run('list').contains('private') &&
          !run('list --json').contains('answer'),
    );
    check(jsonDecode(run('show one --json')).length == 16);
    final pair = jsonDecode(run('show one --limit 2 --json'));
    check(
      pair.first['content'] == 'q10' &&
          pair.last['content'] == 'answer 10\nü\u001b',
    );
    check(!run('show one').contains('\u001b'));
    for (final command in [
      'show ../bad',
      'list --all',
      'show one --limit 201',
      'show one --limit 0',
      'show one --limit many',
      'show one --json --json',
    ]) {
      rejects(() => run(command));
    }
    rejects(() => run('fork one one'));
    rejects(() => run('fork one two'));
    rejects(() => run('fork empty unused'));
    rejects(() => run('fork one ../bad'));
    final legacy = File('$home/.dai/sessions/legacy.json')
      ..createSync(recursive: true);
    legacy.writeAsStringSync('[]');
    rejects(() => run('fork one legacy'));
    Session('reserved', home).load();
    rejects(() => run('fork one reserved'));
    final result = jsonDecode(run('fork one unused --json'));
    check(result['messages'] == 20 && result['name'] == 'unused');
    final copy = Session('unused', home);
    check(
      jsonEncode(copy.recent(limit: 200)) == jsonEncode(a.recent(limit: 200)),
    );
    check(copy.load().length == 16);
    await copy.save([
      {'role': 'user', 'content': 'fork only'},
      {'role': 'assistant', 'content': 'done'},
    ]);
    check(a.recent(limit: 200).length == 20);
    await copy.save([]);
    check(a.recent(limit: 200).length == 20 && copy.recent().isEmpty);
    check(b.recent().first['content'] == 'private');
    await b.save([]);
    check(Store(home).sessions().length == 1);
    print('Local session history passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
