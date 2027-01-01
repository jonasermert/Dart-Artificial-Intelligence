import 'dart:convert';
import 'dart:io';

import '../../tool/retrieval/local_rag.dart' as local;

void check(bool value, String detail) {
  if (!value) throw StateError(detail);
}

Future<void> main() async {
  await checkHostedServices();
  final rows = [
    for (final name in [
      'clone',
      'checkout',
      'host dependencies',
      'host offline replay',
      'index dependencies',
      'index offline replay',
    ])
      {'test': name, 'status': 'pass'},
  ];
  final cacheReport = <String, dynamic>{
    'scope': 'packages',
    'commit': 'a' * 40,
    'complete': true,
    'results': rows,
  };
  check(local.cacheReady(cacheReport), 'Valid package replay rejected');
  check(
    !local.cacheReady({...cacheReport, 'commit': 'main'}),
    'Unpinned package report accepted',
  );
  check(
    !local.cacheReady({
      ...cacheReport,
      'results': [...rows, rows.first],
    }),
    'Duplicate replay accepted',
  );
  check(
    !local.cacheReady({...cacheReport, 'results': rows.sublist(1)}),
    'Partial replay accepted',
  );
  check(
    !local.cacheReady({...cacheReport, 'scope': 'cli'}),
    'Wrong scope accepted',
  );
  rows.last['status'] = 'skip';
  check(!local.cacheReady(cacheReport), 'Skipped replay accepted');
  final child = await Process.start('sleep', ['30']);
  try {
    await local.dockerResult(
      child,
      'test',
      const Duration(milliseconds: 100),
      progress: false,
    );
    throw StateError('Timeout ignored');
  } on StateError catch (e) {
    if (e.message != 'Docker test timed out') rethrow;
  }
  check(await child.exitCode != 0, 'Timed out process survived');
  final echo = await Process.start('printf', ['  arm64\n']);
  check(
    await local.dockerResult(
          echo,
          'test',
          const Duration(seconds: 5),
          progress: false,
        ) ==
        'arm64',
    'Docker output',
  );
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final url = Uri.parse('http://127.0.0.1:${server.port}');
  var mode = 'ok';
  var requests = 0;
  server.listen((req) async {
    requests++;
    check(
      req.method == 'GET' && req.uri.path == '/api/tags',
      'Unexpected host access',
    );
    if (mode == 'redirect') {
      req.response.statusCode = 302;
      req.response.headers.set(
        'location',
        url.resolve('/untrusted').toString(),
      );
    } else {
      req.response.write(
        mode == 'invalid'
            ? '[]'
            : jsonEncode({
                'models': [
                  {'name': 'embeddinggemma:latest'},
                  {'name': mode == 'missing' ? 'qwen3:8b' : 'qwen3:4b'},
                ],
              }),
      );
    }
    await req.response.close();
  });
  try {
    await local.checkHostModels(url);
    for (final failure in ['missing', 'invalid', 'redirect']) {
      mode = failure;
      var rejected = false;
      try {
        await local.checkHostModels(url);
      } on StateError {
        rejected = true;
      }
      check(rejected, 'Accepted $failure');
    }
    check(requests == 4, 'Unexpected model inventory requests');
  } finally {
    await server.close(force: true);
  }
  for (final scenario in [
    'ok',
    'apple-ok',
    'apple-wrong-host',
    'apple-wrong-platform',
    'apple-missing-guard',
    'apple-missing-evidence',
    'apple-wrong-sandbox',
    'wrong-scope',
    'different',
    'failed',
    'skipped',
    'empty',
    'false-success',
    'partial',
    'no-metrics',
    'stale',
    'corpus',
    'wrong-model',
    'invalid-score',
    'bad-time',
    'fractional-retries',
    'offline-retries',
    'missing-retries',
    'duplicate',
    'missing-package-build',
    'missing-cli',
    'missing-package-protocol',
    'wrong-profile',
    'sdk-only',
  ]) {
    final reports = <local.Report>[];
    final result = await local.verifyProfiles(scenario != 'sdk-only', reports, (
      sdk,
    ) async {
      final code = sdk && scenario == 'failed'
          ? 1
          : !sdk && scenario == 'skipped'
          ? 2
          : 0;
      final commit = (!sdk && scenario == 'different' ? 'b' : 'a') * 40;
      final output = sdk && scenario == 'empty'
          ? ''
          : jsonEncode({
              'commit': commit,
              'scope': scenario == 'wrong-scope' ? 'docker' : 'repository',
              if (scenario.startsWith('apple-')) ...{
                'platform': scenario == 'apple-wrong-platform'
                    ? 'linux'
                    : 'macos',
                'abi': scenario == 'apple-wrong-host'
                    ? 'macos_x64'
                    : 'macos_arm64',
                if (scenario != 'apple-missing-guard')
                  'requiredSandboxAbi': 'linux_arm64',
                if (sdk || scenario != 'apple-missing-evidence')
                  'verifiedSandboxAbi': scenario == 'apple-wrong-sandbox'
                      ? 'linux_x64'
                      : 'linux_arm64',
              },
              'indexer': sdk ? 'sdk' : 'package',
              'complete': code == 0,
              'results': [
                for (final name in local.requiredChecks(
                  scenario == 'wrong-profile' ? !sdk : sdk,
                ))
                  if (!(scenario == 'missing-package-protocol' &&
                          name == 'Package repository protocol (loopback)') &&
                      !(scenario == 'missing-cli' &&
                          name == 'compiled CLI commands') &&
                      !(scenario == 'partial' && name == 'live holdout') &&
                      !(scenario == 'missing-package-build' &&
                          name == 'compile index'))
                    {
                      'test': name,
                      if ((name.startsWith('live ') ||
                              name.startsWith('offline ')) &&
                          scenario != 'no-metrics')
                        'metrics': {
                          'mode': name.split(' ').first,
                          'suite': name.split(' ').last,
                          'commit': scenario == 'stale' ? 'c' * 40 : commit,
                          'passed': true,
                          'files': !sdk && scenario == 'corpus' ? 15 : 16,
                          'embeddingModel': scenario == 'wrong-model'
                              ? 'other'
                              : 'embeddinggemma',
                          'retrievalModel': 'qwen3:4b',
                          'recall@3': scenario == 'invalid-score' ? 2 : 1,
                          'mrr@3': sdk ? .75 : 1,
                          'indexMs': sdk ? 30 : 20,
                          if (scenario != 'missing-retries')
                            'chatRetries': name.startsWith('offline ')
                                ? (scenario == 'offline-retries' ? 1 : 0)
                                : scenario == 'fractional-retries'
                                ? 0.5
                                : sdk
                                ? 3
                                : 1,
                          'totalMs': scenario == 'bad-time' ? 0 : 50,
                        },
                      'status': code == 2
                          ? 'skip'
                          : code != 0 || scenario == 'false-success'
                          ? 'fail'
                          : 'pass',
                    },
                if (scenario == 'duplicate')
                  {'test': 'clone', 'status': 'pass'},
              ],
            });
      return (code: code, output: output);
    }, apple: scenario.startsWith('apple-'));
    check(
      reports.length == (scenario == 'sdk-only' ? 1 : 2),
      'Missing profile in $scenario',
    );
    check(
      result ==
          (['ok', 'sdk-only', 'apple-ok'].contains(scenario)
              ? 0
              : scenario == 'skipped'
              ? 2
              : 1),
      'Unexpected status for $scenario',
    );
    if (scenario == 'ok') {
      final delta = local.compareProfiles(reports);
      check(
        delta['development']['mrr@3'] == .25 &&
            delta['development']['chatRetries'] == -2 &&
            delta['holdout']['indexMs'] == -10,
        'Incorrect comparison',
      );
    }
  }
  check(
    local.verifierArgs(false).contains('--offline') &&
        !local.verifierArgs(true).contains('--offline'),
    'Unexpected Pub mode',
  );
  check(
    local.verifierArgs(true, compare: true).contains('--compare'),
    'Missing comparison switch',
  );
  for (final mode in [
    'pass',
    'wrong-strategy',
    'empty-suite',
    'different-model',
    'regression',
    'wrong-delta',
    'wrong-retry-delta',
    'missing',
  ]) {
    final commit = 'c' * 40;
    final rows = <Map<String, dynamic>>[
      for (final name in local.requiredChecks(true))
        if (!name.startsWith('offline ') && !name.startsWith('live '))
          {'test': name, 'status': 'pass'},
    ];
    for (final suite in local.suites) {
      final standard = {
        'suite': suite,
        'tasks': mode == 'empty-suite'
            ? 0
            : suite == 'development'
            ? 10
            : 5,
        'commit': commit,
        'mode': 'live',
        'strategy': 'standard',
        'embeddingModel': 'embeddinggemma',
        'retrievalModel': 'qwen3:4b',
        'files': 16,
        'passed': true,
        'recall@3': 1.0,
        'mrr@3': .9,
        'ndcg@3': .91,
        'totalMs': 300,
        'indexMs': 120,
        'p95Ms': 30,
        'chatRetries': 0,
        'empty': 0,
        'corrections': 0,
        'rejected': 0,
      };
      final adaptive = {
        ...standard,
        'chatRetries': 2,
        'strategy': mode == 'wrong-strategy' ? 'standard' : 'adaptive',
        'embeddingModel': mode == 'different-model'
            ? 'other'
            : 'embeddinggemma',
        'recall@3': mode == 'regression' ? 0.91 : 0.95,
      };
      rows.addAll([
        {
          'test': 'offline $suite',
          'status': 'pass',
          'metrics': {...standard, 'mode': 'offline'},
        },
        {'test': 'live $suite', 'status': 'pass', 'metrics': standard},
        {'test': 'adaptive $suite', 'status': 'pass', 'metrics': adaptive},
        if (mode != 'missing')
          {
            'test': 'comparison $suite',
            'status': 'pass',
            'metrics': {
              'recall@3': mode == 'wrong-delta'
                  ? 0.0
                  : (adaptive['recall@3'] as num) - 1,
              'mrr@3': 0,
              'ndcg@3': 0,
              'p95Ms': 0,
              'chatRetries': mode == 'wrong-retry-delta' ? 1 : 2,
              'empty': 0,
              'corrections': 0,
              'rejected': 0,
            },
          },
      ]);
    }
    final status = await local.verifyProfiles(
      false,
      [],
      (sdk) async => (
        code: 0,
        output: jsonEncode({
          'indexer': 'sdk',
          'scope': 'repository',
          'commit': commit,
          'results': rows,
          'complete': true,
        }),
      ),
      compare: true,
    );
    check(
      status == (mode == 'pass' ? 0 : 1),
      'Unexpected paired verdict $mode',
    );
  }
  final services = local.stack('aarch64', apple: true)['services'] as Map;
  check(
    services.values.every((s) => s['platform'] == 'linux/arm64'),
    'Wrong platform',
  );
  for (final badDaemon in [true, false]) {
    try {
      await local.runLocal(
        (args) async {
          if (args.first == 'info') return badDaemon ? 'x86_64' : 'aarch64';
          if (args.first == 'image' && args[1] == 'inspect')
            return 'linux/amd64';
          if (args.contains('up'))
            throw Exception('Started mismatched architecture');
          return 'cached';
        },
        (_, _) async {},
        (_) async => 0,
        host: 'unix:///var/run/docker.sock',
        apple: true,
      );
      throw Exception('Expected platform rejection');
    } on StateError catch (e) {
      check(
        e.message ==
            (badDaemon
                ? 'Expected ARM64 Docker daemon'
                : 'Expected ARM64 dart:stable image'),
        'Wrong platform failure',
      );
    }
  }
  for (final (arch, tag) in [
    ('aarch64', 'cpu-arm64-1.10'),
    ('x86_64', 'cpu-1.10'),
  ]) {
    final services = local.stack(arch)['services'] as Map;
    check(services['tei']['image'].endsWith(':$tag'), 'Wrong architecture');
    for (final service in services.values) {
      check(
        service['ports'].single.startsWith('127.0.0.1::') &&
            !service.containsKey('volumes'),
        'Unexpected exposure',
      );
    }
  }
  for (final scenario in [
    'remote',
    'up',
    'port',
    'tei-exit',
    'ollama-exit',
    'retry',
    'model',
    'verify',
    'ok',
    'host',
  ]) {
    final useHost = scenario == 'host';
    final calls = <List<String>>[];
    String? project;
    File? spec;
    var verified = false;
    Future<String> fake(List<String> args) async {
      calls.add(args);
      if (args.first == 'info') return 'arm64';
      if (args.first == "image" && args[1] == "inspect") return "linux/arm64";
      if (args.first == 'image') return 'image-id';
      if (args.length == 2 && args.last == 'version') return 'v2';
      check(args[0] == 'compose' && args[1] == '--project-name', 'Wrong scope');
      project ??= args[2];
      check(
        project == args[2] && project!.startsWith('dai-rag-'),
        'Project mismatch',
      );
      spec = File(args[4]);
      check(
        jsonDecode(spec!.readAsStringSync())['services'].length ==
                (useHost ? 1 : 2) &&
            (!useHost ||
                !spec!.readAsStringSync().contains('ollama') &&
                    !args.contains('ollama')),
        'Missing services',
      );
      if (args[5] == 'up' && scenario == 'up' ||
          args[5] == 'exec' && scenario == 'model')
        throw StateError('injected');
      if (args[5] == 'ps')
        return scenario == '${args.last}-exit' ? '' : args.last;
      if (args[5] == 'port')
        return scenario == 'port'
            ? '0.0.0.0:9999'
            : '127.0.0.1:${args[6] == 'tei' ? 9001 : 9002}';
      return '';
    }

    try {
      final code = await local.runLocal(
        fake,
        (uri, checkRunning) async {
          if (scenario.endsWith('-exit') || scenario == 'retry')
            await checkRunning();
        },
        (env) async {
          verified = true;
          check(
            env['DAI_OLLAMA_URL'] ==
                    (useHost
                        ? 'http://127.0.0.1:11434'
                        : 'http://127.0.0.1:9002') &&
                env['DAI_RERANK_URL'] == 'http://127.0.0.1:9001',
            'Wrong endpoints',
          );
          return scenario == 'verify' ? 1 : 0;
        },
        hostOllama: useHost,
        apple: scenario == "host",
        host: scenario == 'remote'
            ? 'ssh://host'
            : 'unix:///var/run/docker.sock',
      );
      check(verified && code == (scenario == 'verify' ? 1 : 0), 'Exit status');
    } on StateError catch (e) {
      if (![
        'injected',
        'Container stopped during startup: tei',
        'Container stopped during startup: ollama',
        'Expected loopback-only port',
        'Select a local Unix socket Docker context.',
      ].contains(e.message))
        rethrow;
    }
    check(
      verified == ['ok', 'verify', 'host', 'retry'].contains(scenario),
      'Unexpected verification',
    );
    if (scenario.endsWith('-exit')) {
      check(
        !calls.any((c) => c.contains('exec')),
        'Downloaded models after container exit',
      );
    }
    if (scenario == 'remote') {
      check(calls.isEmpty, 'Remote access');
      continue;
    }
    check(
      calls.last.contains('down') &&
          calls.where((args) => args.contains('down')).length == 1 &&
          !spec!.existsSync(),
      'Partial cleanup',
    );
  }
  print('Architecture, isolation, partial failure and cleanup tests passed.');
}

Future<void> checkHostedServices() async {
  final tei = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final origin = Uri.parse('http://127.0.0.1:${tei.port}');
  var status = 200, requests = 0;
  tei.listen((request) async {
    requests++;
    check(
      request.uri.path == '/health' && request.method == 'GET',
      'Unexpected TEI access',
    );
    request.response.statusCode = status;
    if (status == 302) request.response.headers.set('location', '/other');
    await request.response.close();
  });
  try {
    for (final code in [200, 302, 503]) {
      status = code;
      var ready = false;
      try {
        await local.checkHostTei(origin);
        ready = true;
      } on StateError catch (error) {
        if (error.message != 'Local TEI is not ready') rethrow;
      }
      check(ready == (code == 200), 'Invalid health verdict for $code');
    }
    check(requests == 3, 'Unexpected TEI redirect');
  } finally {
    await tei.close(force: true);
  }
  for (final result in [0, 1]) {
    final commands = <String>[];
    final code = await local.runLocal(
      (args) async {
        commands.add(args.first);
        if (args.first == 'info') return 'aarch64';
        if (args.first == 'image' && args[1] == 'ls') return 'image-id';
        if (args.first == 'image' && args[1] == 'inspect') return 'linux/arm64';
        throw StateError('Unexpected Docker operation');
      },
      (uri, running) async =>
          throw StateError('Unexpected Compose readiness check'),
      (settings) async {
        check(
          settings['DAI_OLLAMA_URL'] == 'http://127.0.0.1:11434' &&
              settings['DAI_RERANK_URL'] == 'http://127.0.0.1:8080',
          'Incorrect local services',
        );
        return result;
      },
      host: 'unix:///var/run/docker.sock',
      hostTei: true,
      hostOllama: true,
      apple: true,
    );
    check(
      code == result && commands.join(',') == 'info,image,image',
      'Unexpected host lifecycle',
    );
  }
}
