import 'dart:convert';
import 'dart:io';

import '../../tool/fixtures/delivery_eval_fixture.dart';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../cli/delivery/delivery_engine.dart';

void check(bool value, String detail) {
  if (!value) throw Exception(detail);
}

Future<void> main() async {
  final start = Directory.current;
  final dir = Directory.systemTemp.createTempSync('discovery-');
  try {
    Directory.current = dir;
    final cache = Directory('cache').absolute..createSync();
    for (final (name, version) in [
      ('newlib', '1.0.0'),
      ('oldlib', '1.0.0'),
      ('helper', '1.0.0'),
      ('helper', '2.0.0'),
    ]) {
      final pkg = Directory('${cache.path}/hosted/pub.dev/$name-$version')
        ..createSync(recursive: true);
      File('${pkg.path}/pubspec.yaml').writeAsStringSync(
        'name: $name\nversion: $version\nenvironment:\n  sdk: ^3.13.0\n',
      );
      Directory('${pkg.path}/lib').createSync();
      File('${pkg.path}/lib/$name.dart')
          .writeAsStringSync('const offset = 1;\n');
    }
    const manifest =
        'name: fixture\nenvironment:\n  sdk: ^3.13.0\ndependencies:\n  oldlib: ^1.0.0\ndev_dependencies:\n  helper: ^1.0.0\n';
    const moved = 'const start = 1;\n';
    const old = "import 'lib/old.dart';\nint value()=>start;\n";
    const source =
        "import 'lib/nested/new.dart';\nimport 'package:newlib/newlib.dart';\nint value()=>start+offset;\n";
    const test =
        "import 'value.dart';\nvoid main(){\n  if(value()<1)throw StateError('lower bound');\n}\n";
    final updated = test.replaceFirst(
      '}',
      "  if(value()!=2)throw StateError('need offset');\n}",
    );
    Directory('lib').createSync();
    for (final e in {
      'pubspec.yaml': manifest,
      'lib/old.dart': moved,
      'lib/dead.dart': 'const dead=true;',
      'value.dart': old,
      'check.dart': test,
    }.entries) {
      File(e.key).writeAsStringSync(e.value);
    }
    Future<String> git(List<String> a) async {
      final r = await execute('git', a);
      check(r.passed, 'git failure');
      return r.log.trim();
    }

    await git(['init', '-b', 'main']);
    await git(['add', 'lib', 'pubspec.yaml', 'value.dart', 'check.dart']);
    await git([
      '-c',
      'user.name=Fixture',
      '-c',
      'user.email=test@example.invalid',
      '-c',
      'commit.gpgsign=false',
      'commit',
      '-m',
      'base',
    ]);
    final sha = await git(['rev-parse', 'HEAD']);
    final queue = File('state.json')
      ..writeAsStringSync(
        jsonEncode({
          'schema': 1,
          'events': [],
          'issues': [
            {
              'id': 'offset',
              'title': 'Apply offset',
              'acceptance': 'Return two',
              'priority': 1,
              'needs': [],
            },
          ],
        }),
      );
    final initial = queue.readAsStringSync();
    File('config.json').writeAsStringSync(
      jsonEncode({
        'repository': 'example/project',
        'base': 'main',
        'image': 'fixture',
        'tasks': {
          'offset': {
            'discover': true,
            'rag': true,
            'allowDelete': true,
            'allowRename': true,
            'pub': 'dart',
            'command': ['dart', 'check.dart'],
            'redMarker': 'need offset',
          },
        },
      }),
    );
    var veto = true, missing = false, posts = 0;
    final stages = <int>[];
    Future<Packet> ask(String role, Packet data) async {
      switch (role) {
        case 'retrieval':
          return {'content': 'start'};
        case 'discovery':
          check(
            data['inventory'].contains('lib/old.dart') &&
                (data['evidence'] as List).any(
                  (e) => e['path'] == 'lib/old.dart',
                ) &&
                data['pubspec'] == manifest,
            'Missing inventory',
          );
          return {
            'sources': 'value.dart',
            'tests': 'check.dart',
            'context': '',
            'delete': 'lib/dead.dart',
            'rename': 'lib/old.dart->lib/nested/new.dart',
            'addPackages': missing
                ? 'missing@1.0.0'
                : 'newlib@^1.0.0,dev:helper@^2.0.0',
            'removePackages': 'oldlib',
          };
        case 'planner':
          check(
            data['related']['lib/nested/new.dart'] == moved,
            'Missing moved interface',
          );
          return {
            'sources': 'value.dart',
            'tests': 'check.dart',
            'design': 'Update import and use offset',
          };
        case 'feature-tester':
          return {'content': updated};
        case 'feature-builder':
        case 'feature-refiner':
          return {'content': source};
        case 'feature-reviewer':
        case 'integration':
          return {'pass': !veto, 'reason': 'verified'};
        default:
          throw Exception(role);
      }
    }

    final commit = 'c' * 40;
    Future<CheckResult> call(
      String tool,
      List<String> a, {
      String? input,
    }) async {
      if (tool == 'git') return execute(tool, a);
      if (tool == 'docker') {
        // Fixed local fixtures only. No user projects or generated code.
        check(a.first == 'run' && a.contains('--network=none'), 'sandbox');
        final work = dir.createTempSync('stage-');
        final root = Directory('${work.path}/input')..createSync();
        for (final mount in a.where((s) => s.startsWith('type=bind,'))) {
          final src = mount.split('src=')[1].split(',dst=')[0];
          final slot = mount.split('dst=/input/')[1].split(',')[0];
          File(src).copySync('${root.path}/$slot');
        }
        final script = a.indexOf('-ec') + 1;
        final code = a[script]
            .replaceAll('/tmp/job', 'job')
            .replaceAll('/input/', '../input/');
        final result = await Process.run(
          '/bin/sh',
          ['-ec', code, ...a.skip(script + 1)],
          workingDirectory: work.path,
          environment: {
            'PATH':
                '${File(Platform.resolvedExecutable).parent.path}:/usr/bin:/bin',
            'PUB_CACHE': cache.path,
            'PUB_HOSTED_URL': 'https://pub.dev',
          },
        );
        if (!a.contains('resolve')) stages.add(result.exitCode);
        if (a.contains('combined')) {
          check(
            !File('${work.path}/job/lib/dead.dart').existsSync() &&
                !File('${work.path}/job/lib/old.dart').existsSync(),
            'Old paths still present',
          );
          check(
            File('${work.path}/job/lib/nested/new.dart').readAsStringSync() ==
                moved,
            'Move changed contents',
          );
        }
        if (result.exitCode != 0 &&
            !missing &&
            !result.stdout.toString().contains('need offset'))
          throw Exception('${result.stderr} ${result.stdout}');
        return CheckResult(result.exitCode, result.stdout);
      }
      check(tool == 'gh', 'Unexpected tool');
      final path = a[3].replaceFirst('repos/example/project/', '');
      if (input != null) posts++;
      if (path == 'git/trees') {
        final entries = <String, dynamic>{
          for (final row in jsonDecode(input!)['tree']) row['path']: row,
        };
        check(entries.length == 7, 'Wrong tree size');
        for (final path in ['lib/dead.dart', 'lib/old.dart']) {
          check(
            entries[path].containsKey('sha') && entries[path]['sha'] == null,
            'Not deleted',
          );
        }
        check(
          entries['lib/nested/new.dart']['content'] == moved &&
              entries['value.dart']['content'] == source,
          'Wrong files',
        );
        for (final path in ['pubspec.yaml', 'pubspec.lock']) {
          final String content = entries[path]['content'];
          check(
            content.contains('newlib') &&
                !content.contains('oldlib') &&
                content.contains('2.0.0'),
            'Bad dependency tree',
          );
        }
      }
      final response = switch (path) {
        'git/ref/heads/main' => {
          'object': {'sha': sha},
        },
        final key when key == 'git/commits/$sha' => {
          'tree': {'sha': 'base'},
        },
        'git/trees' => {'sha': 'tree'},
        'git/commits' => {'sha': commit},
        'git/refs' => {
          'object': {'sha': commit},
        },
        'pulls' => {
          'html_url': 'https://github.com/example/project/pull/12',
          'head': {'sha': commit},
          'base': {'sha': sha},
        },
        _ => throw Exception(path),
      };
      return CheckResult(0, jsonEncode(response));
    }

    var rejectPatch = true, evaluated = 0;
    final evaluation = await evaluationFixture(
      accept: (patch) {
        evaluated++;
        check(
          patch["changes"]["value.dart"] == source &&
              patch["removed"].contains("lib/dead.dart") &&
              patch["changes"]["lib/nested/new.dart"] == moved &&
              patch["changes"]["pubspec.yaml"].contains("newlib"),
          "Wrong candidate",
        );
        return !rejectPatch;
      },
    );
    Future<String> run() => runDelivery(
      ['state.json', 'config.json', '--publish'],
      call: call,
      evaluation: evaluation,
      ask: ask,
    );
    for (final unavailable in [true, false]) {
      missing = unavailable;
      try {
        await run();
        throw Exception('Expected rejection');
      } on StateError catch (e) {
        check(
          e.message.contains(
            missing ? 'Offline dependency' : 'Structural review',
          ),
          'Unexpected failure $e',
        );
      }
      check(
        posts == 0 && queue.readAsStringSync() == initial,
        'Partial publication',
      );
    }
    veto = false;
    // Interrupt immediately after retrieval, then ensure its responses replay
    // while all structural gates and the independent review execute again.
    final resumeDir = dir.createTempSync('checkpoint-');
    int requests = 0;
    bool interrupted = false;
    Future<Packet> interrupt(String role, Packet input) async {
      if (role == 'retrieval') requests++;
      if (role == 'discovery') throw StateError('interrupted');
      return ask(role, input);
    }

    Future<String> preview(String option, AskWorker agent) => runDelivery(
      ['state.json', 'config.json', option, resumeDir.path],
      call: call,
      ask: agent,
    );
    try {
      await preview('--checkpoint', interrupt);
    } on StateError catch (e) {
      if (e.message != 'interrupted') rethrow;
      interrupted = true;
    }
    check(interrupted && requests > 0, 'Expected interrupted retrieval');
    final replay = await preview('--resume', (role, input) {
      if (role == 'retrieval') throw StateError('Did not reuse retrieval');
      return ask(role, input);
    });
    check(
      jsonDecode(replay)['results'].single['id'] == 'offset' &&
          posts == 0 &&
          queue.readAsStringSync() == initial &&
          stages.length == 4,
      'Unsafe replay',
    );
    stages.clear();
    try {
      await run();
      throw Exception('Expected candidate veto');
    } on StateError catch (e) {
      check(e.message.contains('final candidate'), 'Wrong veto: $e');
    }
    check(
      posts == 0 &&
          evaluated == 1 &&
          queue.readAsStringSync() == initial &&
          !File('state.json.lock').existsSync() &&
          !dir.listSync().any((f) => f.path.endsWith('.pending')),
      'Veto leaked state or GitHub writes',
    );
    rejectPatch = false;
    stages.clear();
    await run();
    check(
      evaluated == 2 &&
          posts == 4 &&
          stages.length == 4 &&
          stages[0] == 0 &&
          stages[1] != 0 &&
          stages[2] == 0 &&
          stages[3] == 0,
      'Unexpected stages $stages',
    );
    check(
      await git(['diff', 'HEAD']) == '' &&
          !File('lib/nested/new.dart').existsSync(),
      'Checkout changed',
    );
    print(
      'Discovery, move, deletion, offline Pub and simulated publication passed. Checks $stages',
    );
  } finally {
    Directory.current = start;
    dir.deleteSync(recursive: true);
  }
}
