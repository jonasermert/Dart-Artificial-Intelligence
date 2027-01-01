import 'dart:convert';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/delivery/feature_worker.dart';

void check(bool value) {
  if (!value) throw Exception('Feature invariant failed');
}

Future<void> reject(Future<dynamic> Function() action) async {
  try {
    await action();
  } on FormatException {
    return;
  } on StateError {
    return;
  }
  throw Exception('Expected rejection');
}

Future<void> main() async {
  final config = <String, dynamic>{
    'sources': ['a.dart', 'b.dart', 'extra.dart'],
    'tests': ['test.dart', 'more.dart'],
    'context': ['read.dart', for (var i = 0; i < 18; i++) 'peer$i.dart'],
    'create': ['b.dart', 'more.dart'],
    'command': ['dart', 'test.dart'],
  };
  final scope = FeatureScope.parse(config);
  for (final bad in [
    {
      'sources': ['../a.dart'],
    },
    {
      'tests': ['A.dart'],
    },
    {
      'create': ['read.dart'],
    },
    {
      'context': ['.git/hooks/a.dart'],
    },
    {'sources': List.generate(25, (i) => 'f$i.dart')},
    {'command': []},
    {
      'create': ['other.dart'],
    },
    {
      'tests': ['test.dart', 'test.dart'],
    },
  ]) {
    await reject(() async => FeatureScope.parse({...config, ...bad}));
  }
  final originals = {
    'a.dart': 'original',
    'test.dart': 'old();',
    'read.dart': 'r' * 17000,
    'extra.dart': 'x' * 17000,
    for (var i = 0; i < 18; i++) 'peer$i.dart': 'Δ' * 2100,
  };
  var attempts = 0, reviews = 0;
  Future<Candidate> exercise({
    String selected = 'b.dart,a.dart',
    bool fail = false,
    bool weaken = false,
    bool veto = false,
  }) async {
    attempts = reviews = 0;
    var integration = 0;
    final runs = <Files>[];
    final result = await developFeature(
      {'id': 'feature'},
      scope,
      originals,
      (role, input) async {
        check(utf8.encode(jsonEncode(input)).length <= 65536);
        check((input['partial'] as List).isNotEmpty);
        check(!(input['partial'] as List).contains(input['target']));
        final path = input['target'];
        switch (role) {
          case 'planner':
            return {
              'sources': selected,
              'tests': 'test.dart,more.dart',
              'design': 'Shared API',
            };
          case 'feature-tester':
            return {
              'content': path == 'test.dart' && !weaken
                  ? 'old();\nnewCheck();'
                  : 'newCheck();',
            };
          case 'feature-builder':
            if (path == 'b.dart') attempts++;
            if (path == 'a.dart')
              check(input['related']['b.dart'] == 'api$attempts');
            if (attempts == 2 && !fail)
              check(input['requestedChanges'] == 'fix imports');
            return {
              'content': path == 'b.dart' ? 'api$attempts' : 'consume$attempts',
            };
          case 'feature-refiner':
            return {'content': input['content']};
          case 'feature-reviewer':
            reviews++;
            check(input['before'] == (originals[path] ?? ''));
            return {'pass': true, 'reason': 'verified'};
          case 'integration':
            check(input['findings'].length == 4);
            integration++;
            return {'pass': integration > 1 && !veto, 'reason': 'fix imports'};
          default:
            throw Exception(role);
        }
      },
      (changes) async {
        runs.add(changes);
        if (changes.isEmpty) return const CheckResult(0, 'baseline');
        if (changes.length == 2) return const CheckResult(1, 'expected');
        check(
          changes.length == 4 &&
              !changes.containsKey('read.dart') &&
              !changes.containsKey('extra.dart'),
        );
        return CheckResult(fail ? 1 : 0, 'check');
      },
    );
    check(
      runs[1].length == 2 &&
          runs[2]['a.dart'] == 'consume1' &&
          runs.last['a.dart'] == 'consume2',
    );
    return result;
  }

  final result = await exercise();
  check(result.changes.length == 4 && reviews == 8 && attempts == 2);
  for (final invalid in [
    'read.dart',
    'a.dart,a.dart',
    'test.dart',
    '../x.dart',
    '',
  ]) {
    await reject(() => exercise(selected: invalid));
    check(attempts == 0);
  }
  await reject(() => exercise(weaken: true));
  await reject(() => exercise(fail: true));
  check(attempts == 3 && reviews == 0);
  await reject(() => exercise(veto: true));
  check(attempts == 3 && reviews == 12);
  print('Feature scope, snapshots, retries and review checks passed.');
}
