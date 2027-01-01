import 'dart:async';
import 'dart:io';

import '../../agent.dart';

void check(bool value) {
  if (!value) throw StateError('Edit verification failed');
}

Future<void> main() async {
  final temp = Directory.systemTemp.createTempSync();
  try {
    final root = temp.resolveSymbolicLinksSync();
    final file = File('$root/doc.txt');
    const edit = {'path': 'doc.txt', 'content': 'new\n'};
    final original = [239, 187, 191, 65, 13, 10];
    file.writeAsBytesSync(original);
    String review = '';
    bool accept = false;
    final a = Agent(
      root,
      'test',
      true,
      confirm: (s) {
        review = s;
        return accept;
      },
    );
    check(await a.execute('write_file', edit) == 'Abgelehnt.');
    check(!a.canUndo && file.readAsBytesSync().join() == original.join());
    check(review.contains(r'A\r"') && review.contains('+ "new"'));
    accept = true;
    check(await a.execute('write_file', edit) == 'Gespeichert.');
    check(file.readAsStringSync() == 'new\n' && a.canUndo);
    accept = false;
    check(await a.undoLastEdit() == 'Abgelehnt.' && a.canUndo);
    accept = true;
    check(await a.undoLastEdit() == 'Edit undone.' && !a.canUndo);
    check(file.readAsBytesSync().join() == original.join());
    await a.execute('read_file', edit);
    file.writeAsStringSync('external');
    check((await a.execute('write_file', edit)).startsWith('File changed'));
    final wait = Completer<bool>();
    final b = Agent(root, 'test', true, confirm: (_) => wait.future);
    final pending = b.execute('write_file', edit);
    check(await b.execute('write_file', edit) == 'Gesperrt.');
    File('$root/replacement').writeAsStringSync('replacement');
    File('$root/replacement').renameSync(file.path);
    wait.complete(true);
    check((await pending).startsWith('File changed'));
    check(file.readAsStringSync() == 'replacement');
    final c = Agent(root, 'test', true, confirm: (_) => true);
    file.deleteSync();
    check(await c.execute('write_file', edit) == 'Gespeichert.');
    check(await c.undoLastEdit() == 'Edit undone.' && !file.existsSync());
    await c.execute('write_file', edit);
    file.writeAsStringSync('keep');
    check((await c.undoLastEdit()).startsWith('File changed'));
    final swap = Agent(
      root,
      'test',
      true,
      confirm: (_) {
        file.deleteSync();
        Link(file.path).createSync('$root/other');
        return true;
      },
    );
    check((await swap.execute('write_file', edit)).startsWith('File changed'));
    check(!File('$root/other').existsSync());
    check(!temp.listSync().any((e) => e.path.contains('.dai-')));
    print('Edit review, conflict and recovery tests passed.');
  } finally {
    temp.deleteSync(recursive: true);
  }
}
