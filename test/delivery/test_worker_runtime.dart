import 'dart:convert';
import 'dart:io';

import '../../tool/fixtures/delivery_eval_fixture.dart';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/delivery/delivery.dart';
import '../../cli/delivery/delivery_gate.dart';
import '../../cli/delivery/worker_runtime.dart';

void verify(bool ok, String message) {
  if (!ok) throw Exception(message);
}

Future<void> main(List<String> args) async {
  final liveGate = args.contains('--gate');
  if (args.any((s) => !const {'--gate', '--live', '--docker'}.contains(s)) ||
      (liveGate && !args.contains('--live'))) {
    throw ArgumentError('Use --docker --live --gate for a real evaluation.');
  }
  final docker = args.contains('--docker');
  final live = args.contains('--live');
  if (live && !docker)
    throw ArgumentError('Live smoke tests require --docker.');
  if (docker) {
    // Refuse to spend live evaluation calls when isolation cannot start.
    final config = jsonDecode(
      File('examples/worker/config.json').readAsStringSync(),
    );
    try {
      final image = await Process.run('docker', [
        'image',
        'inspect',
        config['image'] as String,
        '--format',
        '{{.Id}}',
      ]).timeout(const Duration(seconds: 15));
      if (image.exitCode != 0) {
        throw StateError(
          'Start Docker and install the worker image ${config["image"]} first.',
        );
      }
    } on ProcessException {
      throw StateError('Docker CLI unavailable. No model calls made.');
    }
  }
  final start = Directory.current;
  final dir = Directory.systemTemp.createTempSync('dai-demo-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = Uri.parse('http://127.0.0.1:${server.port}');
  try {
    for (final path in [
      'config.json',
      'queue.json',
      'counter.dart',
      'check.dart',
    ]) {
      File('examples/worker/$path').copySync('${dir.path}/$path');
    }
    Directory.current = dir;
    final old = File('check.dart').readAsStringSync();
    final test = old.replaceFirst(
      '}',
      "  if (count(-1) != 0) throw StateError('negative count');\n}",
    );
    const fixed = 'int count(int value) => value < 0 ? 0 : value;\n';
    final roles = <String>[];
    final stages = <String>[];
    var veto = false;

    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      final messages = body['messages'] as List;
      if (messages.length == 1) {
        verify(
          !body.containsKey('tools') && messages.single['role'] == 'user',
          'Evaluation tools or history',
        );
        final String prompt = messages.single['content'];
        final builder = body['model'] == 'builder';
        final patch = !builder && prompt.contains('negative count');
        verify(
          builder ? prompt == 'Return 42' : body['model'] == 'independent',
          'Unexpected gate model',
        );
        stages.add(
          builder
              ? 'generate'
              : patch
              ? 'patch'
              : 'judge',
        );
        request.response.write(
          jsonEncode({
            'done': true,
            'message': {
              'role': 'assistant',
              'content': builder
                  ? '42'
                  : jsonEncode({
                      'pass': !(patch && veto),
                      'reason': 'fixture comparison',
                    }),
            },
          }),
        );
        await request.response.close();
        return;
      }
      verify(
        messages.length == 2 && !body.containsKey('tools'),
        'Unexpected model privileges',
      );
      final role = instructions.entries
          .singleWhere(
            (e) => e.value == jsonDecode(messages.last['content'])['task'],
          )
          .key;
      verify(
        messages.last['content'].contains('Keep the public API.'),
        'Missing PRP boundaries',
      );
      roles.add(role);
      final reply = role == 'reviewer'
          ? {'pass': true, 'reason': 'Both cases covered'}
          : {'content': role == 'tester' ? test : fixed};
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
      verify(result.passed, 'git ${a.first}');
      return result.log.trim();
    }

    await git(['init', '-b', 'main']);
    await git(['add', 'counter.dart', 'check.dart']);
    await git([
      '-c',
      'user.name=Fixture',
      '-c',
      'user.email=test@example.invalid',
      '-c',
      'commit.gpgsign=false',
      'commit',
      '-m',
      'baseline',
    ]);
    final sha = await git(['rev-parse', 'HEAD']);
    final commit = 'c' * 40;
    var posts = 0, containers = 0;
    var stale = false, failPR = false;
    Future<CheckResult> call(
      String tool,
      List<String> a, {
      String? input,
    }) async {
      if (tool == 'git') return execute(tool, a);
      if (tool == 'docker') {
        if (a.first == 'rm') return execute(tool, a);
        containers++;
        for (final flag in [
          '--network=none',
          '--read-only',
          '--cap-drop=ALL',
          '--user=65534:65534',
          '--pull=never',
        ]) {
          verify(a.contains(flag), 'Missing $flag');
        }
        verify(
          a.where((s) => s.endsWith(',readonly')).length == 3,
          'Unexpected mounts',
        );
        if (docker) return execute(tool, a);
        // Only run the known, static fixture here. No model code on the host.
        String mounted(String name) => File(
          a
              .singleWhere((s) => s.endsWith('dst=/input/$name,readonly'))
              .split('src=')[1]
              .split(',dst=')[0],
        ).readAsStringSync();
        final source = mounted('source'), check = mounted('test');
        verify(
          [fixed, 'int count(int value) => value;\n'].contains(source) &&
              [old, test].contains(check),
          'Unexpected fixture',
        );
        final work = dir.createTempSync('check-');
        File('${work.path}/counter.dart').writeAsStringSync(source);
        File('${work.path}/check.dart').writeAsStringSync(check);
        final result = await Process.run(Platform.resolvedExecutable, [
          '${work.path}/check.dart',
        ], workingDirectory: work.path);
        final token = a.singleWhere((s) => s.startsWith('DAI_CHECK_'));
        return CheckResult(
          result.exitCode,
          '$token\n${result.stdout}${result.stderr}',
        );
      }
      verify(tool == 'gh' && a[2] == 'github.com', 'Unexpected publisher');
      final path = a[3].replaceFirst('repos/example/project/', '');
      final body = input == null ? null : jsonDecode(input);
      if (input != null) {
        if (!live)
          verify(
            stages.join(',') == 'generate,judge,patch' && !veto,
            'Write before approval',
          );
        posts++;
      }
      if (path == 'pulls' && failPR) return const CheckResult(1, '');
      if (path == 'pulls')
        verify(body['draft'] == true && body['base'] == 'main', 'Not draft');
      if (path == 'git/trees')
        verify(
          body['tree'].length == 2 && body['base_tree'] == 'base',
          'Wrong tree',
        );
      final payload = switch (path) {
        'git/ref/heads/main' => {
          'object': {'sha': stale ? 'old' : sha},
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
          'html_url': 'https://github.com/example/project/pull/1',
          'head': {'sha': commit},
          'base': {'sha': sha},
        },
        _ => throw Exception(path),
      };
      return CheckResult(0, jsonEncode(payload));
    }

    // A real run must never load synthetic calibration or send it to a model.
    DeliveryEvaluation? evaluation;
    if (!live) {
      final fixture = await evaluationFixture();
      final reports = dir.createTempSync('evaluation-');
      File('${reports.path}/baseline.json')
          .writeAsStringSync(jsonEncode(fixture.baseline));
      File('${reports.path}/reviewed.json')
          .writeAsStringSync(jsonEncode(fixture.review));
      evaluation = DeliveryEvaluation.environment(
        environment: {
          'DAI_EVAL_DIR': reports.path,
          'DAI_OLLAMA_URL': url.toString(),
          'DAI_BUILDER_MODEL': fixture.builder,
          'DAI_JUDGE_MODEL': fixture.judge,
        },
      );
    }

    Future<String> run(bool publish) => autoCommand(
      ['queue.json', 'config.json', if (publish) '--publish'],
      call: call,
      evaluation: evaluation,
      ask: live ? askOllama : (role, input) => workerRequest(role, input, url),
    );
    final queue = File('queue.json');
    if (!live) {
      final plan = jsonDecode(
        File('${start.path}/examples/pocock/plan.json').readAsStringSync(),
      )..['commit'] = sha;
      File('plan.json').writeAsStringSync(jsonEncode(plan));
      queue.writeAsStringSync(deliveryCommand(['prp', 'plan.json']));
    }
    final initial = queue.readAsStringSync();
    if (!liveGate) await run(false);
    verify(
      posts == 0 && queue.readAsStringSync() == initial,
      'Local run wrote state',
    );
    if (!live) {
      verify(
        roles.join(',') == 'tester,builder,refiner,reviewer' && containers == 4,
        'Worker routing',
      );
      verify(stages.isEmpty, 'Preview contacted the evaluation server');
      veto = true;
      try {
        await run(true);
        throw Exception('Expected patch veto');
      } on StateError catch (e) {
        verify(
          e.message.contains('final candidate'),
          'Unexpected veto failure',
        );
      }
      verify(
        stages.join(',') == 'generate,judge,patch' &&
            posts == 0 &&
            queue.readAsStringSync() == initial,
        'Veto changed state or published',
      );
      veto = false;
      for (final mismatch in [true, false]) {
        stages.clear();
        stale = mismatch;
        failPR = !mismatch;
        try {
          await run(true);
          throw Exception('Expected publication failure');
        } on StateError catch (e) {
          verify(
            e.message.contains(stale ? 'differs' : 'gh api'),
            'Unexpected error: $e',
          );
        }
        verify(queue.readAsStringSync() == initial, 'Failed run updated state');
      }
      failPR = false;
      posts = 0;
      stages.clear();
    }
    if (!live || liveGate) {
      await run(true);
      verify(
        jsonDecode(queue.readAsStringSync())['events'].last['action'] == 'pass',
        'No review evidence',
      );
      verify(
        jsonDecode(await run(true))['status'] == 'idle' && posts == 4,
        'Duplicate publication',
      );
    }
    verify(
      await git(['diff', 'HEAD']).then((s) => s.isEmpty),
      'Modified checkout',
    );
    print(
      'Worker smoke passed. Docker=$docker, live model=$live, live gate=$liveGate, GitHub simulated.',
    );
  } finally {
    Directory.current = start;
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
