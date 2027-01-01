import 'dart:convert';
import 'dart:io';

import 'package:dart_evals/dart_evals.dart';

void check(bool ok) {
  if (!ok) throw StateError('Check failed');
}

Future<void> rejects(Future<dynamic> Function() f) async {
  try {
    await f();
  } on FormatException {
    return;
  }
  throw StateError('Expected FormatException');
}

Future<void> main() async {
  final tasks = (jsonDecode(
    File('example/cases.json').readAsStringSync(),
  ) as List).cast<Data>().map(Task.read).toList();
  final runner = Runner();
  final oracle = {for (final t in tasks) t.prompt: t.expected};
  final good = await runner.run(
    tasks,
    (q) async => oracle[q]!,
    version: 'fixture',
    repeat: 2,
    record: true,
  );
  check(
    good['passed'] == 60 &&
        runner.replay(jsonDecode(jsonEncode(good)))['passed'] == 60,
  );
  var n = 0;
  final bad = await runner.run(
    tasks,
    (q) async => n++ == 0 ? 'wrong' : oracle[q]!,
    version: 'candidate',
    repeat: 2,
  );
  check(
    bad['passed'] == 59 && bad['anyPass'] == 1 && bad['allPass'] == 29 / 30,
  );
  check(!jsonEncode(bad).contains(tasks.first.prompt));
  check(compare(good, bad)['regressions'].single == tasks.first.id);
  await rejects(() async => runner.replay(bad));
  await rejects(
    () => runner.run([tasks.first, tasks.first], (q) async => q, version: 'v'),
  );
  final fail = await runner.run(
    [tasks.first],
    (q) async => throw StateError('private'),
    version: 'v',
  );
  check(fail['errors'] == 1 && !jsonEncode(fail).contains('private'));
  check(
    !jsonFields('oops', '{"x":true}') &&
        !jsonFields('{"x":"true"}', '{"x":true}'),
  );
  final verdict = await judge(
    good,
    (q) async => '{"pass":true,"reason":"ok"}',
    version: 'fake',
  );
  check(verdict['labels'].length == 60);
  check(verdict['labels'].first['needsReview'] == false);
  final mismatch = await runner.run(
    [Task('width', 'Widget?', 'SizedBox')],
    (q) async => 'DoorBrick',
    version: 'test',
    record: true,
  );
  final reviewed = await judge(
    mismatch,
    (q) async =>
        jsonEncode({'pass': true, 'reason': 'The candidate names a widget.'}),
    version: 'test',
  );
  final label = reviewed['labels'].single;
  check(
    label['rulePass'] == false &&
        label['judge'] == true &&
        label['needsReview'] == true &&
        label['human'] == null,
  );
  await rejects(() => judge(good, (q) async => '{}', version: 'fake'));
  await rejects(
    () async => calibrate((verdict['labels'] as List).cast<Data>()),
  );
  for (final reason in ['', '  ', 'Brief evidence.', 'brief evidence']) {
    for (final pass in [true, false]) {
      await rejects(
        () => judge(
          good,
          (q) async => jsonEncode({'pass': pass, 'reason': reason}),
          version: 'placeholder',
        ),
      );
    }
  }
  final pilot = calibrate([
    {'id': 'flutter-9', 'attempt': 1, 'judge': true, 'human': false},
    {'id': 'flutter-12', 'attempt': 1, 'judge': true, 'human': true},
  ]);
  check(
    pilot['tn'] == 1 &&
        pilot['fn'] == 1 &&
        pilot['precision'] == null &&
        pilot['recall'] == 0 &&
        pilot['accuracy'] == .5,
  );
  final m = calibrate([
    for (var i = 0; i < 100; i++)
      {
        'id': 'case$i',
        'attempt': 1,
        'human': i >= 20,
        'judge': i >= 10 && (i < 20 || i >= 24),
      },
  ]);
  check(m['accuracy'] == .86 && m['recall'] == .5 && m['specificity'] == .95);
  print(
    '30 cases, 60 trials per version, replay, privacy, regression and calibration passed',
  );
}
