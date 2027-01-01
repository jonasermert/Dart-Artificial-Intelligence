import 'dart:io';
import 'dart:convert';

import '../cli/eval_command.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  try {
    var calls = 0;
    Future<String> fake(String q) async {
      calls++;
      return '2';
    }

    final path = '${dir.path}/record.json';
    final report = await command(
      [
        'run',
        'packages/dart_evals/example/cases.json',
        '--record',
        '--repeat',
        '2',
      ],
      fake,
      'fixture',
    );
    File(path).writeAsStringSync(report);
    final replay = jsonDecode(await command(['replay', path], fake, 'fixture'));
    final delta = jsonDecode(
      await command(['compare', path, path], fake, 'fixture'),
    );
    if (calls != 60 || replay['passed'] != 4 || delta['regressions'].isNotEmpty)
      throw StateError('Unexpected trial counts');
    final sheet = jsonDecode(await command(['blind', path], fake, 'fixture'));
    final rows = sheet['answers'] as List;
    if (rows.length != 60 ||
        rows.any(
          (r) =>
              r['human'] != null ||
              r.containsKey('pass') ||
              r.containsKey('judge') ||
              r.containsKey('reason'),
        ) ||
        calls != 60) {
      throw StateError('Review must be blind and offline');
    }
    final human = File('${dir.path}/human.json');
    var evaluations = 0;
    Future<dynamic> submitReview() async {
      human.writeAsStringSync(jsonEncode(sheet));
      return jsonDecode(
        await command(['review', path, human.path], (q) async {
          evaluations++;
          return '{"pass":true,"reason":"fixture"}';
        }, 'judge'),
      );
    }

    Future<void> invalidReview() async {
      try {
        await submitReview();
      } on FormatException {
        if (evaluations != 0) throw StateError('Sent unvalidated worksheet');
        return;
      }
      throw StateError('Accepted invalid worksheet');
    }

    await invalidReview();
    for (final r in rows) {
      r['human'] = r['attempt'] == 1;
    }
    final original = rows.first;
    rows[0] = rows.last;
    await invalidReview();
    rows[0] = {...original, 'output': 'altered'};
    await invalidReview();
    rows[0] = original;
    sheet['answers'] = rows.reversed.toList();
    final merged = await submitReview();
    if (evaluations != 60 ||
        merged['labels'].any((l) => l['human'] != (l['attempt'] == 1))) {
      throw StateError('Incorrect mapping of repeated trials');
    }
    print('Independent review and validation passed');
    final labels = jsonDecode(
      await command(
        ['judge', path],
        (q) async => '{"pass":true,"reason":"fixture"}',
        'judge',
      ),
    );
    for (final label in labels['labels']) {
      label['human'] = true;
    }
    File(path).writeAsStringSync(jsonEncode(labels));
    if (jsonDecode(await command(['calibrate', path], fake, 'fixture'))['tn'] !=
        60)
      throw StateError('Calibration');
    print('Run, replay, compare, judge and calibrate passed');
    final baseline = jsonDecode(report);
    final current = File('${dir.path}/current.json')..writeAsStringSync(report);
    final base = File('${dir.path}/base.json')..writeAsStringSync(report);
    // Construct an all-green recording with known generation times.
    for (final row in baseline['rows']) {
      row['output'] = row['task']['expected'];
      row['pass'] = true;
      row['spans'][0]['us'] = 1500;
    }
    void saveCurrent() => current.writeAsStringSync(jsonEncode(baseline));
    saveCurrent();
    final metrics = jsonDecode(
      await command(
        ['benchmark', base.path, current.path, '0.02', '0.01'],
        fake,
        'unused',
      ),
    );
    if (metrics['after']['estimatedCost'] != 0.6 ||
        metrics['after']['p95Ms'] != 1.5 ||
        metrics['improvements'].isEmpty)
      throw StateError('Benchmark');
    base.writeAsStringSync(current.readAsStringSync());
    labels['source'] = '2025-01-01T00:00:00Z';
    final votes = labels['labels'];
    votes[0]['human'] = votes[0]['judge'] = false;
    for (int i = 1; i <= 12; i++) {
      votes[i]['judge'] = false;
    }
    var judged = 0;
    Future<dynamic> gate({bool accept = true, String model = 'judge'}) async {
      File(path).writeAsStringSync(jsonEncode(labels));
      judged = 0;
      final output = await command(['gate', base.path, current.path, path], (
        q,
      ) async {
        judged++;
        return jsonEncode({'pass': accept, 'reason': 'fixture verdict'});
      }, model);
      if (output.contains('fixture verdict') || output.contains('"prompt"'))
        throw StateError('Raw output');
      return jsonDecode(output);
    }

    if (!(await gate())['accepted'] || judged != 60)
      throw StateError('80% boundary');
    if ((await gate(accept: false))['rejected'].length != 60)
      throw StateError('Judge rejection');
    if ((await gate(model: 'fixture'))['accepted'] || judged != 0)
      throw StateError('Wrong judge');
    votes[13]['judge'] = false;
    if ((await gate())['accepted'] || judged != 0)
      throw StateError('Low agreement');
    votes[13]['judge'] = true;
    baseline['rows'][0]['pass'] = false;
    baseline['rows'][0]['output'] = 'wrong';
    saveCurrent();
    if ((await gate())['regressions'].isEmpty || judged != 0)
      throw StateError('Regression');
    baseline['rows'][0]['pass'] = true;
    saveCurrent();
    try {
      await gate();
      throw StateError('Forged pass accepted');
    } on FormatException {
      if (judged != 0) throw StateError('Unexpected inference');
    }
    print('Evaluation gate and benchmark passed');
    final suite = File('${dir.path}/golden.json')..writeAsStringSync('[]');
    final review = File('${dir.path}/review.json');
    final approval = {
      'source': baseline['time'],
      'labels': [
        for (final index in [0, 1])
          {...votes[index], 'human': false, 'rulePass': true, 'promote': true},
        {...votes[2], 'human': false},
      ],
    };
    Future<String> promote() {
      review.writeAsStringSync(jsonEncode(approval));
      return command(
        ['promote', suite.path, base.path, review.path],
        (_) async => throw StateError('Unexpected inference'),
        'offline',
      );
    }

    Future<void> mustReject() async {
      try {
        await promote();
      } on FormatException {
        return;
      }
      throw StateError('Unsafe promotion');
    }

    final expanded = await promote();
    if (expanded != jsonEncode([baseline['rows'][0]['task']]) ||
        suite.readAsStringSync() != '[]') {
      throw StateError('Expected one clean task');
    }
    suite.writeAsStringSync(expanded);
    await mustReject();
    suite.writeAsStringSync('[]');
    final first = (approval['labels'] as List).first;
    first['human'] = null;
    await mustReject();
    first['human'] = false;
    approval['source'] = 'unrelated';
    await mustReject();
    print('Offline failure promotion passed');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
