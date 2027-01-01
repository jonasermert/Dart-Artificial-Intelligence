import 'dart:io';
import 'dart:convert';

import '../../agent.dart';
import '../../cli/sessions.dart';

void check(bool ok) {
  if (!ok) throw StateError('archive check failed');
}

void reject(void Function() run) {
  try {
    run();
  } on StateError {
    return;
  } on FormatException {
    return;
  }
  throw StateError('Invalid archive accepted');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  try {
    final a = Session('private_name', dir.path);
    for (int i = 0; i < 11; i++) {
      await a.save([
        {'role': 'user', 'content': 'question $i\nü'},
        {'role': 'assistant', 'content': 'reply $i'},
      ]);
    }
    await Session('other', dir.path).save([
      {'role': 'user', 'content': 'unrelated'},
      {'role': 'assistant', 'content': 'reply'},
    ]);
    final folder =
        jsonDecode(
              sessionCommand(dir.path, ['export', a.name, dir.path, '--json']),
            )['folder']
            as String;
    final file = File('$folder/session.json');
    final original = file.readAsStringSync();
    check(
      !original.contains('private_name') && !original.contains('unrelated'),
    );
    final home = '${dir.path}/new home';
    String restore(String name, {bool apply = false}) => jsonDecode(
      sessionCommand(home, [
        'restore',
        folder,
        name,
        if (apply) '--apply',
        '--json',
      ]),
    )['status'];
    check(restore('copy') == 'ready' && !Directory(home).existsSync());
    check(
      restore('copy', apply: true) == 'restored' &&
          restore('copy') == 'conflict',
    );
    reject(() => restore('copy', apply: true));
    reject(() => restore('../bad', apply: true));
    final copy = Session('copy', home);
    check(
      jsonEncode(copy.recent(limit: 100)) == jsonEncode(a.recent(limit: 100)),
    );
    final archive = SessionArchive.read(Directory(folder));
    final taken = Session('taken', home);
    check(!taken.occupied);
    taken.load();
    reject(() => archive.restore(taken));
    File('$home/.dai/sessions/legacy.json').createSync(recursive: true);
    check(restore('legacy') == 'conflict');
    for (final bad in [
      'bad',
      '[]',
      '{}',
      original.replaceFirst('"schema":1', '"schema":2'),
      original.replaceFirst('"user"', '"system"'),
      original.replaceFirst('"assistant"', '"user"'),
      original.replaceFirst('"schema":', '"tools":[],"schema":'),
      '{"schema":1,"messages":[]}',
    ]) {
      file.writeAsStringSync(bad);
      reject(() => restore('bad', apply: true));
    }
    file.writeAsBytesSync([255, 254]);
    reject(() => restore('bad'));
    file.openSync(mode: FileMode.write)
      ..truncateSync(SessionArchive.maxBytes + 1)
      ..closeSync();
    reject(() => restore('bad'));
    final moved = file.renameSync('$folder/real');
    Link(file.path).createSync(moved.path);
    reject(() => restore('bad'));
    check(
      !Session('bad', home).occupied && copy.recent(limit: 100).length == 22,
    );
    print('Archive transfer, validation and conflict checks passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
