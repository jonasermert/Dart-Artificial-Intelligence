import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:typed_data';

import 'retrieval_delta.dart';

import 'dart:math';

typedef Command = Future<String> Function(List<String> args);
typedef Verify = Future<int> Function(Map<String, String> environment);
final hostOrigin = Uri.parse('http://127.0.0.1:11434');
final teiOrigin = Uri.parse('http://127.0.0.1:8080');
Future<void> checkHostTei(Uri origin) async {
  if (origin.scheme != 'http' || origin.host != '127.0.0.1') {
    throw StateError('Expected local TEI');
  }
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  Future<void> health() async {
    final request = await client.getUrl(origin.resolve('/health'));
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != 200) throw StateError('Local TEI is not ready');
  }

  try {
    await health().timeout(const Duration(seconds: 10));
  } on IOException {
    throw StateError('Cannot reach local TEI at $origin');
  } on TimeoutException {
    throw StateError('Local TEI did not respond');
  } finally {
    client.close(force: true);
  }
}

const modelNames = ['embeddinggemma', 'qwen3:4b'];

/// Check local inventory before starting containers or sharing source.
Future<void> checkHostModels(Uri origin) async {
  if (origin.scheme != 'http' || origin.host != '127.0.0.1') {
    throw StateError('Expected local Ollama');
  }
  final client = HttpClient()..findProxy = (_) => 'DIRECT';
  Future<void> readTags() async {
    final req = await client.getUrl(origin.resolve('/api/tags'));
    req.followRedirects = false;
    final response = await req.close();
    if (response.statusCode != 200)
      throw StateError('Cannot list Ollama models');
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 1048576) throw FormatException();
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map || data['models'] is! List) throw FormatException();
    final names = {
      for (final row in data['models'] as List)
        if (row is Map && row['name'] is String) row['name'],
    };
    for (final model in modelNames) {
      if (!names.contains(model) &&
          (model.contains(':') || !names.contains('$model:latest'))) {
        throw StateError(
          'Missing local Ollama model $model. Run ollama pull $model first.',
        );
      }
    }
  }

  try {
    await readTags().timeout(const Duration(seconds: 10));
  } on IOException {
    throw StateError('Cannot reach local Ollama at $origin');
  } on TimeoutException {
    throw StateError('Local Ollama did not respond');
  } on FormatException {
    throw StateError('Invalid local Ollama inventory');
  } finally {
    client.close(force: true);
  }
}

Map<String, Object> stack(
  String arch, {
  bool hostOllama = false,
  bool apple = false,
}) {
  final tag = switch (arch) {
    'arm64' || 'aarch64' => 'cpu-arm64-1.10',
    'amd64' || 'x86_64' => 'cpu-1.10',
    _ => throw UnsupportedError('Expected ARM64 or x86-64 Docker'),
  };
  return {
    'services': {
      if (!hostOllama)
        'ollama': {
          if (apple) 'platform': 'linux/arm64',
          'image': 'ollama/ollama:latest',
          'ports': ['127.0.0.1::11434'],
          'environment': {
            'OLLAMA_CONTEXT_LENGTH': '8192',
            'OLLAMA_NUM_PARALLEL': '1',
          },
        },
      'tei': {
        if (apple) 'platform': 'linux/arm64',
        'image': 'ghcr.io/huggingface/text-embeddings-inference:$tag',
        'ports': ['127.0.0.1::80'],
        'command': ['--model-id', 'BAAI/bge-reranker-base', '--port', '80'],
      },
    },
  };
}

Future<int> runLocal(
  Command docker,
  Future<void> Function(Uri, Future<void> Function()) wait,
  Verify verify, {
  required String host,
  bool apple = false,
  bool hostOllama = false,
  bool hostTei = false,
}) async {
  if (hostTei && !hostOllama) throw StateError('Host TEI requires host Ollama');
  if (!host.startsWith('unix:///'))
    throw StateError('Select a local Unix socket Docker context.');
  final arch = await docker(['info', '--format', '{{.Architecture}}']);
  if (apple && !['arm64', 'aarch64'].contains(arch))
    throw StateError('Expected ARM64 Docker daemon');
  final spec = stack(arch, hostOllama: hostOllama, apple: apple);
  if (!hostTei) await docker(['compose', 'version']);
  if (await docker(['image', 'ls', '--quiet', 'dart:stable']) == '')
    await docker(['pull', if (apple) '--platform=linux/arm64', 'dart:stable']);
  if (apple &&
      await docker([
            'image',
            'inspect',
            '--format',
            '{{.Os}}/{{.Architecture}}',
            'dart:stable',
          ]) !=
          'linux/arm64')
    throw StateError('Expected ARM64 dart:stable image');
  Future<int> verifyWith(Uri ollama, Uri tei) => verify({
    'DAI_OLLAMA_URL': ollama.toString(),
    'DAI_RERANK_URL': tei.toString(),
    'DAI_DOCKER_IMAGE': 'dart:stable',
    'DAI_EMBED_MODEL': modelNames.first,
    'DAI_RETRIEVAL_MODEL': modelNames.last,
  });
  if (hostTei) return verifyWith(hostOrigin, teiOrigin);
  final temp = Directory.systemTemp.createTempSync('dai-local-');
  final random = Random.secure();
  final project =
      'dai-rag-${List.generate(12, (_) => random.nextInt(16).toRadixString(16)).join()}';
  final file = File('${temp.path}/compose.json');
  final prefix = ['compose', '--project-name', project, '--file', file.path];
  Future<String> compose(List<String> args) => docker([...prefix, ...args]);
  Future<Uri> endpoint(String name, String port) async {
    final published = await compose(['port', name, port]);
    if (!RegExp(r'^127\.0\.0\.1:[0-9]{1,5}$').hasMatch(published))
      throw StateError('Expected loopback-only port');
    return Uri.parse('http://$published');
  }

  Future<void> ready(String service, Uri uri) async {
    await wait(uri, () async {
      final running = await compose([
        'ps',
        '--status',
        'running',
        '--services',
        service,
      ]);
      if (!LineSplitter.split(running).contains(service)) {
        throw StateError('Container stopped during startup: $service');
      }
    });
  }

  var started = false;
  try {
    file.writeAsStringSync(jsonEncode(spec));
    await compose(['config', '--quiet']);
    stderr.writeln('Starting isolated project $project');
    started = true;
    await compose(['up', '--detach', '--pull', 'missing']);
    final ollama = hostOllama ? hostOrigin : await endpoint('ollama', '11434');
    final tei = await endpoint('tei', '80');
    await ready('tei', tei.resolve('/health'));
    if (!hostOllama) {
      await ready('ollama', ollama.resolve('/api/tags'));
      for (final model in modelNames) {
        stderr.writeln('Fetching $model in temporary Ollama');
        await compose(['exec', '-T', 'ollama', 'ollama', 'pull', model]);
      }
    }
    return await verifyWith(ollama, tei);
  } finally {
    try {
      if (started) await compose(['down', '--volumes', '--timeout', '10']);
    } catch (_) {
      stderr.writeln(
        'Cleanup failed. Retained ${file.path} for docker compose -p $project -f ${file.path} down --volumes',
      );
      rethrow;
    }
    temp.deleteSync(recursive: true);
  }
}

typedef Report = Map<String, dynamic>;
typedef ProfileRunner = Future<({int code, String output})> Function(bool sdk);

/// Required evidence for the launcher's --docker --live invocation.
Set<String> requiredChecks(bool sdk) => {
  'clone',
  'checkout',
  'test_discovery',
  'test_code_rag',
  'test_rag_models',
  'test_rag_refresh',
  'test_rag_process',
  'test_rag_services',
  'test_sdk_graph',
  'test_outline',
  'test_project_memory',
  'test_retrieval_history',
  'test_system_sqlite',
  'offline development',
  'offline holdout',
  'discovery runtime',
  'sandbox mounts',
  'Docker sandbox',
  'probe embeddings',
  'probe chat',
  'probe reranker',
  'probe pipeline',
  if (sdk) ...[
    'compile SDK index',
    'SDK repository protocol (loopback)',
  ] else ...[
    'host dependencies',
    'compile CLI',
    'compiled CLI commands',
    'worker retries',
    'index dependencies',
    'index analysis',
    'SQLite rollback',
    'compile index',
    'Package repository protocol (loopback)',
  ],
  'SQLite and AST integration',
  'live development',
  'live holdout',
};

const suites = ['development', 'holdout'];
const measures = ['recall@3', 'mrr@3', 'indexMs', 'totalMs', 'chatRetries'];

bool validMetrics(Object? raw, String test, String commit) {
  if (raw is! Report ||
      raw['commit'] != commit ||
      !const ['live', 'offline'].contains(raw['mode']) ||
      !suites.contains(raw['suite']) ||
      '${raw['mode']} ${raw['suite']}' != test ||
      raw['passed'] != true ||
      raw['files'] is! int ||
      raw['files'] <= 0)
    return false;
  for (final name in measures) {
    final value = raw[name];
    if (value is! num || !value.isFinite || value < 0) return false;
    if (name.endsWith('@3') ? value > 1 : value is! int) return false;
  }
  if (raw['mode'] == 'offline' && raw['chatRetries'] != 0) return false;
  return raw['indexMs'] <= raw['totalMs'] &&
      raw['recall@3'] >= .8 &&
      raw['mrr@3'] >= .6 &&
      (raw['mode'] != 'live' ||
          (raw['embeddingModel'] == modelNames.first &&
              raw['retrievalModel'] == modelNames.last));
}

/// Called only after both complete profiles have passed validation.
Report compareProfiles(List<Report> profiles) {
  Report metrics(Report profile, String test) =>
      (profile['results'] as List).singleWhere(
            (r) => r['test'] == test,
          )['metrics']
          as Report;
  final deltas = <String, dynamic>{};
  for (final suite in suites) {
    final sdk = metrics(profiles.first, 'live $suite');
    final package = metrics(profiles.last, 'live $suite');
    deltas[suite] = {for (final key in measures) key: package[key] - sdk[key]};
  }
  return deltas;
}

bool passedProfile(
  List results,
  bool sdk,
  String commit, {
  bool compare = false,
}) {
  final seen = <String>{};
  int? files;
  for (final row in results) {
    if (row is! Map ||
        row['status'] != 'pass' ||
        row['test'] is! String ||
        !seen.add(row['test']))
      return false;
    final test = row['test'] as String;
    if (test.startsWith('live ') || test.startsWith('offline ')) {
      final metrics = row['metrics'];
      if (!validMetrics(metrics, test, commit)) return false;
      files ??= metrics['files'] as int;
      if (files != metrics['files']) return false;
    }
  }
  if (compare) {
    for (final suite in suites) {
      Map? find(String name) {
        for (final row in results) {
          if (row['test'] == name && row['metrics'] is Map)
            return row['metrics'];
        }
        return null;
      }

      final base = find('live $suite'),
          candidate = find('adaptive $suite'),
          summary = find('comparison $suite');
      if (base == null ||
          candidate == null ||
          summary == null ||
          !validMetrics(candidate, 'live $suite', commit))
        return false;
      final delta = retrievalDelta(base, candidate);
      if (!passesDelta(delta) ||
          delta.entries.any((e) => summary[e.key] != e.value))
        return false;
    }
  }
  return seen.containsAll(requiredChecks(sdk));
}

List<String> verifierArgs(bool sdk, {bool compare = false}) => [
  'tool/verify_rag.dart',
  if (sdk) '--sdk',
  if (!sdk) '--offline',
  '--docker',
  '--live',
  if (compare) '--compare',
];

/// Never mark an empty, stale or partial run as a successful comparison.
Future<int> verifyProfiles(
  bool packages,
  List<Report> reports,
  ProfileRunner run, {
  bool compare = false,
  bool apple = false,
}) async {
  var status = 0;
  for (final sdk in [true, if (packages) false]) {
    final expected = sdk ? 'sdk' : 'package';
    final response = await run(sdk);
    try {
      final report = jsonDecode(response.output);
      if (report is! Report ||
          report['indexer'] != expected ||
          report['commit'] is! String ||
          !RegExp(r'^[a-f0-9]{40,64}$').hasMatch(report['commit']) ||
          report['results'] is! List ||
          (report['results'] as List).isEmpty ||
          (response.code == 0 &&
              (report['complete'] != true ||
                  report['scope'] != 'repository' ||
                  (apple &&
                      (report['platform'] != 'macos' ||
                          report['abi'] != 'macos_arm64' ||
                          report['requiredSandboxAbi'] != 'linux_arm64' ||
                          report['verifiedSandboxAbi'] != 'linux_arm64')) ||
                  !passedProfile(
                    report['results'],
                    sdk,
                    report['commit'],
                    compare: compare,
                  )))) {
        throw FormatException('Incomplete verifier report');
      }
      reports.add(report);
      if (response.code != 0)
        status = response.code == 2 && status != 1 ? 2 : 1;
    } on FormatException {
      reports.add({
        'indexer': expected,
        'complete': false,
        'error': 'Invalid verifier output',
        'exit': response.code,
      });
      status = 1;
    }
  }
  if (reports.length > 1 &&
      reports.every((r) => r.containsKey('commit')) &&
      reports.first['commit'] != reports.last['commit']) {
    stderr.writeln('Verification profiles used different commits.');
    return 1;
  }
  if (status == 0 && reports.length == 2) {
    int files(Report r) => (r['results'] as List).singleWhere(
      (row) => row['test'] == 'live development',
    )['metrics']['files'];
    if (files(reports.first) != files(reports.last)) {
      stderr.writeln('Verification profiles used different corpus sizes.');
      return 1;
    }
  }
  return status;
}

/// Drain both pipes concurrently. Pull progress can be many megabytes.
Future<String> dockerResult(
  Process p,
  String operation,
  Duration limit, {
  required bool progress,
}) async {
  var expired = false;
  final timer = Timer(limit, () {
    expired = true;
    p.kill(ProcessSignal.sigkill);
  });
  try {
    final buffer = BytesBuilder(copy: false);
    final streams = Future.wait<void>([
      p.stderr.forEach(stderr.add),
      p.stdout.forEach((chunk) {
        if (progress) {
          stderr.add(chunk);
        } else {
          if (buffer.length + chunk.length > 1048576) {
            throw StateError('Oversized Docker response');
          }
          buffer.add(chunk);
        }
      }),
    ], eagerError: true);
    await streams;
    final code = await p.exitCode;
    if (expired) throw StateError('Docker $operation timed out');
    if (code != 0) throw StateError('Docker $operation failed with $code');
    return utf8.decode(buffer.takeBytes()).trim();
  } catch (_) {
    p.kill(ProcessSignal.sigkill);
    rethrow;
  } finally {
    timer.cancel();
  }
}

bool cacheReady(Report report) {
  final rows = report['results'];
  final expected = {
    'clone',
    'checkout',
    'host dependencies',
    'host offline replay',
    'index dependencies',
    'index offline replay',
  };
  return report['scope'] == 'packages' &&
      report['commit'] is String &&
      RegExp(r'^(?:[0-9a-f]{40}|[0-9a-f]{64})$').hasMatch(report['commit']) &&
      report['complete'] == true &&
      rows is List &&
      rows.every(
        (row) =>
            row is Map &&
            row['status'] == 'pass' &&
            expected.remove(row['test']),
      ) &&
      expected.isEmpty;
}

Future<void> main(List<String> args) async {
  final apple = args.contains('--require-apple-silicon');
  final offlinePackages = args.contains('--offline-packages');
  final compare = args.contains('--compare');
  final hostOllama = args.contains('--host-ollama');
  final hostTei = args.contains('--host-tei');
  if (!args.contains('--start') ||
      (hostTei && !hostOllama) ||
      (offlinePackages && !args.contains('--with-packages')) ||
      args.any(
        (s) => ![
          '--start',
          '--host-ollama',
          '--host-tei',
          '--require-apple-silicon',
          '--compare',
          '--with-packages',
          '--offline-packages',
        ].contains(s),
      )) {
    stderr.writeln(
      'Use dart tool/retrieval/local_rag.dart --start [--require-apple-silicon] [--compare] [--host-ollama [--host-tei]] [--with-packages [--offline-packages]] to run local checks. Missing images and temporary models may be downloaded.',
    );
    exitCode = 64;
    return;
  }
  final reports = <Report>[];
  Report? packageCheck;
  Directory? preparedLocks;
  String? failure;
  var stage = 'docker';
  exitCode = 1;
  Process? active;
  bool cancelled = false;
  void stop(ProcessSignal _) {
    cancelled = true;
    active?.kill();
  }

  final signals = [
    ProcessSignal.sigint.watch().listen(stop),
    ProcessSignal.sigterm.watch().listen(stop),
  ];
  final env = Map.of(Platform.environment)
    ..removeWhere((k, v) => k.startsWith('COMPOSE_') || k.startsWith('DAI_'));
  env['COMPOSE_DISABLE_ENV_FILE'] = '1';
  Future<({int code, String output})> runVerifier(
    List<String> command,
    Map<String, String> settings,
  ) async {
    if (cancelled) throw StateError('Interrupted');
    final p = active = await Process.start(
      Platform.resolvedExecutable,
      command,
      environment: {...env, ...settings},
      includeParentEnvironment: false,
    );
    try {
      final output = p.stdout.transform(utf8.decoder).join();
      final errors = p.stderr.listen(stderr.add).asFuture<void>();
      final code = await p.exitCode;
      await errors;
      if (cancelled) throw StateError('Interrupted');
      return (code: code, output: await output);
    } finally {
      active = null;
    }
  }

  Future<String> docker(List<String> args) async {
    if (cancelled && !args.contains('down')) throw StateError('Interrupted');
    final p = active = await Process.start(
      'docker',
      args,
      environment: env,
      includeParentEnvironment: false,
    );
    final progress = args.contains('pull') || args.contains('up');
    try {
      return await dockerResult(
        p,
        args.first,
        Duration(minutes: progress ? 60 : 2),
        progress: progress,
      );
    } finally {
      active = null;
    }
  }

  Future<void> wait(Uri uri, Future<void> Function() checkRunning) async {
    final clock = Stopwatch()..start();
    while (!cancelled && clock.elapsed < const Duration(minutes: 15)) {
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      try {
        final request = await client
            .getUrl(uri)
            .timeout(const Duration(seconds: 4));
        request.followRedirects = false;
        final response = await request.close().timeout(
          const Duration(seconds: 4),
        );
        if (response.statusCode == 200) return;
      } on IOException {
        /* starting */
      } on TimeoutException {
        /* starting */
      } finally {
        client.close(force: true);
      }
      await checkRunning();
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    throw StateError(
      cancelled ? 'Interrupted' : 'Service did not become ready: $uri',
    );
  }

  try {
    if (apple) {
      stage = 'architecture';
      if (Abi.current() != Abi.macosArm64)
        throw StateError('Use native ARM64 Dart on macOS');
      env['DOCKER_DEFAULT_PLATFORM'] = 'linux/arm64';
      stage = 'docker';
    }
    if (args.contains('--with-packages')) {
      stage = 'package-cache';
      preparedLocks = Directory.systemTemp.createTempSync('dai-package-locks-');
      final result = await runVerifier(
        [
          'tool/verify_rag.dart',
          '--prepare-packages',
          if (offlinePackages) '--offline',
        ],
        {'DAI_PREPARED_LOCKS': preparedLocks.path},
      );
      final report = jsonDecode(result.output);
      if (report is! Report) throw StateError('Invalid package cache report');
      packageCheck = report;
      if (result.code != 0 || !cacheReady(report)) {
        throw StateError(
          'Package preparation failed. Check packageCheck.results and retry with Pub access or a populated cache.',
        );
      }
      stage = 'docker';
    }
    if (hostOllama) {
      stage = 'host-ollama';
      await checkHostModels(hostOrigin);
      if (hostTei) {
        stage = 'host-tei';
        await checkHostTei(teiOrigin);
      }
      stage = 'docker';
    }
    final host =
        env['DOCKER_HOST'] ??
        await docker([
          'context',
          'inspect',
          '--format',
          '{{.Endpoints.docker.Host}}',
        ]);
    if (env.containsKey('DOCKER_CONTEXT') && env.containsKey('DOCKER_HOST'))
      throw StateError('Ambiguous Docker context');
    if (!host.startsWith('unix:///'))
      throw StateError('Select a local Unix socket Docker context.');
    env.remove('DOCKER_CONTEXT');
    env['DOCKER_HOST'] = host;
    exitCode = await runLocal(
      docker,
      wait,
      (settings) async {
        stage = 'verification';
        final status = await verifyProfiles(
          args.contains('--with-packages'),
          reports,
          (sdk) => runVerifier(
            [
              ...verifierArgs(sdk, compare: compare),
              if (apple) '--require-apple-silicon',
            ],
            {
              ...settings,
              if (!sdk && preparedLocks != null)
                'DAI_PREPARED_LOCKS': preparedLocks.path,
              if (packageCheck != null)
                'DAI_VERIFY_COMMIT': packageCheck['commit'] as String,
              'NO_PROXY': '127.0.0.1,localhost',
              'no_proxy': '127.0.0.1,localhost',
            },
          ),
          compare: compare,
          apple: apple,
        );
        stage = 'cleanup';
        return status;
      },
      host: host,
      apple: apple,
      hostOllama: hostOllama,
      hostTei: hostTei,
    );
  } on ProcessException catch (e) {
    failure = 'Executable unavailable: ${e.executable}';
    stderr.writeln(
      'Cannot start ${e.executable}. Check Docker Desktop and PATH.',
    );
    exitCode = 127;
  } on StateError catch (e) {
    failure = e.message;
    stderr.writeln(e.message);
    exitCode = cancelled ? 130 : 1;
  } catch (e) {
    failure = e.runtimeType.toString();
    stderr.writeln('Local verification failed during $stage ($failure).');
    exitCode = 1;
  } finally {
    try {
      preparedLocks?.deleteSync(recursive: true);
    } on FileSystemException {
      stage = 'cleanup';
      failure = 'Could not remove temporary package lockfiles';
      exitCode = 1;
    }
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'complete': exitCode == 0 && reports.isNotEmpty,
        'exit': exitCode,
        if (failure != null) ...{'stage': stage, 'error': failure},
        'profiles': reports,
        if (packageCheck != null) 'packageCheck': packageCheck,
        if (apple) 'requiredArchitecture': 'macos_arm64 + linux_arm64',
        if (exitCode == 0 && reports.length == 2)
          'packageMinusSdk': compareProfiles(reports),
      }),
    );
    for (final sub in signals) {
      await sub.cancel();
    }
  }
}
