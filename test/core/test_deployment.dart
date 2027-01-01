import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../check.dart' show check;
import '../../cli/deployment.dart';
import '../../cli/jobs.dart';
import '../../desktop/lib/core/core.dart';

void reject(void Function() work) {
  try {
    work();
  } catch (_) {
    return;
  }
  throw StateError('Expected rejection');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  final src = '${dir.path}/old';
  final dst = '${dir.path}/new';
  try {
    final session = Session('memory', src);
    session.load();
    await session.save([
      {'role': 'user', 'content': 'hello'},
      {'role': 'assistant', 'content': '世界'},
    ]);
    Jobs(src).add('weekly', 10080, 'exercise', 'tiny');
    File('$src/.dai/token').writeAsStringSync('excluded-marker');
    session.use(
      (db) => db.execute(
        "CREATE TABLE secrets AS SELECT 'excluded-marker' AS token",
      ),
    );
    final path = stateCommand(src, ['backup', dir.path]);
    final file = File('$path/state.json');
    final original = file.readAsStringSync();
    check(!original.contains('excluded-marker'));
    check(
      stateCommand(dst, ['verify', path]) ==
          '{"messages":2,"migrated":1,"jobs":1}',
    );
    check(!Directory(dst).existsSync());
    final restore = ['restore', path, '--apply'];
    reject(() => stateCommand(dst, ['restore', path]));
    stateCommand(dst, restore);
    check(Session('memory', dst).recent().last['content'] == '世界');
    final copy = stateCommand(dst, ['backup', dir.path]);
    check(File('$copy/state.json').readAsStringSync() == original);
    reject(() => stateCommand(dst, restore));
    final busy = '${dir.path}/busy';
    Jobs(busy).add('existing', 1, 'prompt', 'tiny');
    reject(() => stateCommand(busy, restore));
    check(Store(busy).sessions().isEmpty);
    file.writeAsStringSync('$original ');
    reject(() => stateCommand(dst, ['verify', path]));
    final malformed = jsonDecode(original);
    malformed['jobs'][0][1] = 0;
    file.writeAsStringSync(jsonEncode(malformed));
    File('$path/sha256')
        .writeAsStringSync(sha256.convert(file.readAsBytesSync()).toString());
    reject(() => stateCommand(dst, ['verify', path]));
    print('Deployment round trip, rollback and corruption checks passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
