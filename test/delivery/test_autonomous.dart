import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/delivery/delivery.dart';

void check(bool ok) {
  if (!ok) throw StateError('Check failed.');
}

Future<void> reject(Future<dynamic> Function() action) async {
  try {
    await action();
  } on FormatException {
    return;
  } on StateError {
    return;
  }
  throw Exception('Expected rejection.');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('ready-');
  try {
    final path = File('examples/pocock/queue.json')
        .copySync('${dir.path}/queue')
        .path;
    List ready() => jsonDecode(deliveryCommand(['ready', path]));
    check(ready().map((i) => i['id']).join(',') == 'save,empty');
    File(path).writeAsStringSync(
      deliveryCommand(['record', path, 'save', 'start', 'agent', 'base']),
    );
    check(ready().single['id'] == 'empty');
  } finally {
    dir.deleteSync(recursive: true);
  }
  final config = {
    'test': 'test/check.dart',
    'source': 'lib/a.dart',
    'command': ['dart', 'test'],
  };
  for (final bad in [
    '../a.dart',
    '/tmp/a.dart',
    '.git/a.dart',
    'test/check.dart',
    'x.sh',
  ]) {
    await reject(() async => Assignment.parse({...config, 'source': bad}));
  }
  final task = Assignment.parse(config);
  var calls = 0;
  Future<Candidate> exercise({
    bool baseline = true,
    bool red = true,
    bool weaken = false,
    bool broken = false,
    bool veto = false,
    bool malformed = false,
  }) {
    calls = 0;
    var reviews = 0;
    return develop(
      {'id': 'sample'},
      task,
      {task.source: 'old', task.test: 'check();'},
      (role, input) async {
        calls++;
        return switch (role) {
          'tester' => {'content': weaken ? 'removed' : 'check();\nnewCheck();'},
          'builder' => {'content': 'new'},
          'refiner' => {'content': 'final'},
          'reviewer' =>
            malformed
                ? {'pass': 'true'}
                : {'pass': !veto && ++reviews > 1, 'reason': 'coverage'},
          _ => throw Exception('bad role'),
        };
      },
      (files) async {
        if (files.isEmpty) return CheckResult(baseline ? 0 : 1, 'baseline');
        if (files.length == 1) return CheckResult(red ? 1 : 0, 'red');
        check(files[task.test] == 'check();\nnewCheck();');
        return CheckResult(broken ? 1 : 0, 'result');
      },
    );
  }

  final ok = await exercise();
  check(ok.attempts == 2 && ok.changes[task.source] == 'final' && calls == 7);
  await reject(() => exercise(baseline: false));
  check(calls == 0);
  await reject(() => exercise(red: false));
  await reject(() => exercise(weaken: true));
  await reject(() => exercise(broken: true));
  check(calls == 4);
  await reject(() => exercise(veto: true));
  check(calls == 10);
  await reject(() => exercise(malformed: true));
  print('Autonomous worker checks passed.');
}
