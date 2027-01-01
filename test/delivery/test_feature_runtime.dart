import 'dart:convert';
import 'dart:io';

import '../../tool/fixtures/delivery_eval_fixture.dart';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/delivery/feature_worker.dart';
import '../../cli/delivery/worker_runtime.dart';

void check(bool valid, String what) {
  if (!valid) throw Exception(what);
}

Future<void> main(List<String> args) async {
  final docker = args.contains('--docker');
  final live = args.contains('--live');
  if (live && !docker) throw ArgumentError('Live smoke requires Docker.');
  final start = Directory.current;
  final dir = Directory.systemTemp.createTempSync('feature-');
  final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = Uri.parse('http://127.0.0.1:${http.port}');
  try {
    for (final file in Directory(
      'examples/feature',
    ).listSync().whereType<File>()) {
      file.copySync('${dir.path}/${file.uri.pathSegments.last}');
    }
    Directory.current = dir;
    final original = File('check.dart').readAsStringSync();
    final expected = {
      'counter.dart':
          "import 'lib/range.dart';\nint count(int value) => bounded(value);\n",
      'label.dart': "import 'lib/range.dart';\nString label(int value) => 'Count: \${bounded(value)}';\n",
      'lib/range.dart': "import '../limits.dart';\nint bounded(int value) => value.clamp(0, maximum);\n",
      'check.dart':
          "import 'checks/label.dart';\n" +
          original.replaceFirst(
            '}',
            """  if (count(-1) != 0) throw StateError('negative count');
  if (count(100) != 99) throw StateError('overflow');
  checkLabels();
}""",
          ),
      'checks/label.dart': """import '../label.dart';
void checkLabels() {
  if (label(-1) != 'Count: 0' || label(100) != 'Count: 99') throw StateError('labels');
}
""",
    };
    final roles = <String>[];
    http.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      final spec = jsonDecode(body['messages'].last['content']);
      final input = jsonDecode(spec['inputs']['stdin']);
      final role = featureInstructions.entries
          .singleWhere((e) => e.value == spec['task'])
          .key;
      roles.add(role);
      final reply = switch (role) {
        'planner' => {
          'sources': 'lib/range.dart,counter.dart,label.dart',
          'tests': 'checks/label.dart,check.dart',
          'design': 'Shared clamp, independent labels.',
        },
        'feature-reviewer' ||
        'integration' => {'pass': true, 'reason': 'verified'},
        _ => {'content': expected[input['target']]},
      };
      check(
        body['format']['required'].length == reply.length,
        'Model output schema',
      );
      request.response.write(
        jsonEncode({
          'done': true,
          'message': {'role': 'assistant', 'content': jsonEncode(reply)},
        }),
      );
      await request.response.close();
    });
    Future<String> git(List<String> a) async {
      final result = await execute('git', a);
      check(result.passed, 'git ${a.first}');
      return result.log.trim();
    }

    await git(['init', '-b', 'main']);
    Link('alias').createSync('untracked');
    File('regular').writeAsStringSync('file');
    await git(['add', 'regular']);
    await git([
      'add',
      'alias',
      'check.dart',
      'counter.dart',
      'label.dart',
      'limits.dart',
    ]);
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
    final statuses = <int>[];
    final commit = 'e' * 40;
    var posts = 0;
    Future<CheckResult> call(
      String tool,
      List<String> a, {
      String? input,
    }) async {
      if (tool == 'git') return execute(tool, a);
      if (tool == 'docker') {
        if (docker) return execute(tool, a);
        // Only exercise the fixed fixture. No live model or user checkout.
        check(
          !live && a.first == 'run' && a.last == 'check.dart',
          'Fixture only',
        );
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
          },
        );
        statuses.add(result.exitCode);
        return CheckResult(result.exitCode, '${result.stdout}${result.stderr}');
      }
      check(tool == 'gh' && !live, 'Unexpected publication');
      final path = a[3].replaceFirst('repos/example/project/', '');
      if (input != null) posts++;
      if (path == 'git/trees') {
        final tree = jsonDecode(input!)['tree'] as List;
        check(
          tree.length == 5 &&
              tree.every((e) => expected[e['path']] == e['content']),
          'Unexpected tree',
        );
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

    final evaluation = await evaluationFixture();
    Future<String> run(String config, bool publish) => autoCommand(
      ['queue.json', config, if (publish) '--publish'],
      call: call,
      evaluation: evaluation,
      ask: live ? askOllama : (role, input) => workerRequest(role, input, url),
    );
    for (final invalid in [
      'alias/bad.dart',
      'limits.dart',
      'regular/child.dart',
    ]) {
      var data = File('config.json')
          .readAsStringSync()
          .replaceAll('lib/range.dart', invalid);
      if (invalid == 'limits.dart')
        data = data.replaceFirst('["limits.dart"]', '[]');
      File('bad.json').writeAsStringSync(data);
      try {
        await run('bad.json', false);
        throw Exception('Expected rejection');
      } on FormatException catch (e) {
        check(
          e.message.contains('parent') || e.message.contains('exists'),
          'Wrong error $e',
        );
      }
    }
    final result = jsonDecode(await run('config.json', !live));
    if (!live) {
      check(
        result['results'].single['phase'] == 'approve' && posts == 4,
        'Expected one draft',
      );
      check(
        roles.first == 'planner' &&
            roles.last == 'integration' &&
            roles.where((r) => r == 'feature-reviewer').length == 5,
        'Review routing',
      );
      if (!docker)
        check(
          statuses.length == 4 &&
              statuses[0] == 0 &&
              statuses[1] != 0 &&
              statuses[2] == 0 &&
              statuses[3] == 0,
          'Expected baseline, red, green, rerun.',
        );
    }
    check(
      (await git(['diff', 'HEAD'])).isEmpty &&
          !File('lib/range.dart').existsSync(),
      'Checkout changed',
    );
    print(
      'Feature smoke passed. Docker=$docker, live=$live, GitHub simulated. Checks $statuses',
    );
  } finally {
    await http.close(force: true);
    Directory.current = start;
    dir.deleteSync(recursive: true);
  }
}
