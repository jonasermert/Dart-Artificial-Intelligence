import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'checks/docker_readiness.dart';
import 'checks/pub_diagnostic.dart';
import 'retrieval/retrieval_delta.dart';

/// Run from a trusted checkout. All package resolution and builds use a
/// disposable clone. Keep the report on stdout and progress on stderr.
Future<void> main(List<String> args) async {
  final prepare = args.contains('--prepare-packages');
  if (prepare &&
      args.any((a) => !['--prepare-packages', '--offline'].contains(a))) {
    stderr.writeln('dart tool/verify_rag.dart --prepare-packages [--offline]');
    exitCode = 64;
    return;
  }
  final dockerOnly = args.contains('--docker-only');
  if (dockerOnly &&
      args.any(
        (a) => !['--docker-only', '--require-apple-silicon'].contains(a),
      )) {
    stderr.writeln(
      'dart tool/verify_rag.dart --docker-only [--require-apple-silicon]',
    );
    exitCode = 64;
    return;
  }
  final servicesOnly = args.contains('--services-only');
  if (servicesOnly && args.length != 1) {
    stderr.writeln('dart tool/verify_rag.dart --services-only');
    exitCode = 64;
    return;
  }
  final cliOnly = args.contains('--cli-only');
  if (cliOnly && args.any((a) => !['--cli-only', '--offline'].contains(a))) {
    stderr.writeln('dart tool/verify_rag.dart --cli-only [--offline]');
    exitCode = 64;
    return;
  }
  final compare = args.contains('--compare');
  final apple = args.contains('--require-apple-silicon');
  if ((apple &&
          ((!dockerOnly && !args.contains('--docker')) ||
              Abi.current() != Abi.macosArm64)) ||
      (compare && !args.contains('--live')) ||
      args.any(
        (s) => ![
          '--services-only',
          '--prepare-packages',
          '--docker-only',
          '--cli-only',
          '--sdk',
          '--require-apple-silicon',
          '--live',
          '--docker',
          '--compare',
          '--offline',
        ].contains(s),
      )) {
    stderr.writeln(
      'dart tool/verify_rag.dart [--sdk] [--offline] [--docker [--require-apple-silicon]] [--live [--compare]]',
    );
    exitCode = 64;
    return;
  }
  final sdk = args.contains('--sdk');
  final temp = Directory.systemTemp.createTempSync('dai-verify-');
  final root = '${temp.path}/repo';
  final dart = Platform.resolvedExecutable;
  final results = <Map<String, Object?>>[];
  final env = Map.of(Platform.environment)
    ..removeWhere((k, v) => k.startsWith('DAI_') || k.startsWith('GIT_'));
  env['DART_SUPPRESS_ANALYTICS'] = 'true';
  final original = Platform.environment;
  final binary = '${temp.path}/rag-index';
  var sha = '';
  void record(String name, String status, {String? reason, Map? metrics}) {
    results.add({
      'test': name,
      'status': status,
      if (reason != null) 'reason': reason,
      if (metrics != null) 'metrics': metrics,
    });
    stderr.writeln('$status $name${reason == null ? '' : ' ($reason)'}');
  }

  Future<bool> step(
    String name,
    List<String> command, {
    String? cwd,
    String? skip,
    bool live = false,
    bool metrics = false,
    int minutes = 5,
  }) async {
    if (skip != null) {
      record(name, 'skip', reason: skip);
      return false;
    }
    stderr.writeln('Running $name');
    try {
      final process = await Process.start(
        command.first,
        command.skip(1).toList(),
        workingDirectory: cwd ?? root,
        includeParentEnvironment: false,
        environment: {
          ...env,
          if (live) ...{
            'DAI_RAG_CACHE': '${temp.path}/cache',
            'DAI_RAG_INDEXER': binary,
            for (final k in [
              'DAI_OLLAMA_URL',
              'DAI_EMBED_MODEL',
              'DAI_RETRIEVAL_MODEL',
              'DAI_RERANK_URL',
            ])
              if (original.containsKey(k)) k: original[k]!,
          },
        },
      );
      final log = StringBuffer();
      final diagnostic =
          command.length >= 3 && command[1] == 'pub' && command[2] == 'get'
          ? PubDiagnostic(offline: command.contains('--offline'))
          : null;
      Future<void> read(
        Stream<List<int>> stream,
        bool capture, {
        bool error = false,
      }) async {
        await for (final text in stream.transform(
          const Utf8Decoder(allowMalformed: true),
        )) {
          diagnostic?.add(text, stderr: error);
          if (capture) {
            log.write(text);
          } else {
            stderr.write(text);
          }
        }
      }

      final streams = Future.wait([
        read(process.stdout, metrics),
        read(process.stderr, false, error: true),
      ]);
      final timer = Timer(
        Duration(minutes: minutes),
        () => process.kill(ProcessSignal.sigkill),
      );
      late int code;
      try {
        code = await process.exitCode;
        await streams;
      } finally {
        timer.cancel();
      }
      Map? summary;
      if (metrics && log.isNotEmpty) {
        final parsed = jsonDecode(log.toString()) as Map;
        summary = Map.of(parsed)
          ..remove('results')
          ..remove('cases');
      }
      record(
        name,
        code == 0 ? 'pass' : 'fail',
        reason: switch ((name, code)) {
          (_, 0) => null,
          _ when diagnostic?.reason != null => diagnostic!.reason,
          (final label, 10) when label.startsWith('probe ') =>
            'connection unavailable',
          (final label, 11) when label.startsWith('probe ') =>
            'service timed out',
          (final label, 12) when label.startsWith('probe ') =>
            'TLS handshake failed',
          (final label, 13) when label.startsWith('probe ') =>
            'HTTP error, check endpoint and model',
          (final label, 14) when label.startsWith('probe ') =>
            'invalid response or configuration',
          ('Docker sandbox', final status) =>
            DockerIssue.values
                    .where((e) => e.code == status)
                    .firstOrNull
                    ?.reason ??
                'exit $status',
          _ => 'exit $code',
        },
        metrics: summary,
      );
      return code == 0;
    } on ProcessException {
      record(name, 'fail', reason: 'executable unavailable');
    } on FormatException {
      record(name, 'fail', reason: 'invalid report');
    }
    return false;
  }

  final locks = original['DAI_PREPARED_LOCKS'];
  final get = [
    dart,
    'pub',
    'get',
    if (args.contains('--offline')) '--offline',
    if (locks != null && !prepare) '--enforce-lockfile',
  ];
  // Only the launcher shares these files between disposable checkouts.
  void transferLock(String label, String directory) {
    final saved = File('$locks/$sha-$label.lock');
    final local = File('$directory/pubspec.lock');
    final source = prepare ? local : saved;
    final target = prepare ? saved : local;
    if (FileSystemEntity.typeSync(source.path, followLinks: false) !=
            FileSystemEntityType.file ||
        source.lengthSync() == 0 ||
        source.lengthSync() > 4194304) {
      throw const FileSystemException('Invalid prepared lockfile');
    }
    if (!prepare &&
        FileSystemEntity.typeSync(target.path, followLinks: false) ==
            FileSystemEntityType.file) {
      target.deleteSync();
    }
    target.createSync(exclusive: true);
    target.writeAsBytesSync(source.readAsBytesSync());
  }

  Future<bool> checkCli() async {
    final deps = await step('host dependencies', get);
    final cli = '${temp.path}/dai';
    final built = await step(
      'compile CLI',
      [dart, 'compile', 'exe', 'agent.dart', '-o', cli],
      skip: deps ? null : 'host dependencies unavailable',
      minutes: 10,
    );
    await step('compiled CLI commands', [
      dart,
      'test/delivery/test_compiled_delivery.dart',
      cli,
    ], skip: built ? null : 'CLI unavailable');
    await step('worker retries', [
      dart,
      'test/delivery/test_worker_retries.dart',
    ], skip: deps ? null : 'host dependencies unavailable');

    return deps;
  }

  var verifiedArmSandbox = false;
  Future<void> checkDocker() async {
    if (Platform.isLinux || Platform.isMacOS)
      await step('sandbox mounts', [
        dart,
        'test/retrieval/test_rag_docker.dart',
        '--check-mounts',
      ]);
    final docker = dockerOnly || args.contains('--docker');
    final image = original['DAI_DOCKER_IMAGE'] ?? 'dart:stable';
    if (docker && !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9./_:@-]*$').hasMatch(image)) {
      record('Docker sandbox', 'fail', reason: 'invalid DAI_DOCKER_IMAGE');
      return;
    }
    final passed = await step(
      'Docker sandbox',
      [dart, 'test/retrieval/test_rag_docker.dart', image, if (apple) '--arm64'],
      skip: !docker ? 'use --docker' : null,
      minutes: 15,
    );
    verifiedArmSandbox = apple && passed;
  }

  Future<bool> checkServices() async {
    if (!servicesOnly && !args.contains('--live')) return true;
    var ready = true;
    for (final service in ['embeddings', 'chat', 'reranker']) {
      final ok = await step(
        'probe $service',
        [dart, 'tool/checks/check_rag_services.dart', service],
        live: true,
        skip: service == 'reranker' && !original.containsKey('DAI_RERANK_URL')
            ? 'missing DAI_RERANK_URL'
            : null,
      );
      ready = ready && ok;
    }

    return step(
      'probe pipeline',
      [dart, 'tool/checks/check_rag_services.dart', 'pipeline'],
      live: true,
      skip: ready ? null : 'individual probes incomplete',
      minutes: 20,
    );
  }

  try {
    final head = Process.runSync(
      'git',
      ['rev-parse', '--verify', 'HEAD'],
      environment: env,
      includeParentEnvironment: false,
    );
    sha = (head.stdout as String).trim();
    if (head.exitCode != 0 || !RegExp('^[a-f0-9]{40,64}\$').hasMatch(sha))
      throw StateError('Expected Git checkout');
    final expected = original['DAI_VERIFY_COMMIT'];
    if (expected != null && expected != sha) {
      record(
        'checkout',
        'fail',
        reason: 'HEAD changed after package preparation',
      );
      return;
    }
    if (!await step('clone', [
      'git',
      'clone',
      '--quiet',
      '--no-checkout',
      '--no-hardlinks',
      '--local',
      Directory.current.absolute.path,
      root,
    ], cwd: temp.path))
      return;
    if (!await step('checkout', ['git', 'checkout', '-q', '--detach', sha]))
      return;
    if (prepare) {
      for (final (label, directory) in [
        ('host', root),
        ('index', '$root/tool/rag_index'),
      ]) {
        final resolved = await step('$label dependencies', get, cwd: directory);
        final replayed = await step(
          '$label offline replay',
          [dart, 'pub', 'get', '--offline', '--enforce-lockfile'],
          cwd: directory,
          skip: resolved ? null : 'dependency resolution failed',
        );
        if (replayed && locks != null) transferLock(label, directory);
      }
      return;
    }
    if (locks != null && !sdk && !dockerOnly && !servicesOnly) {
      if (!args.contains('--offline') || expected == null) {
        record(
          'package locks',
          'fail',
          reason: 'Expected offline mode and pinned HEAD',
        );
        return;
      }
      try {
        transferLock('host', root);
        if (!cliOnly) transferLock('index', '$root/tool/rag_index');
      } on FileSystemException {
        record(
          'package locks',
          'fail',
          reason: 'Prepared lockfiles unavailable for this commit',
        );
        return;
      }
    }
    if (dockerOnly) {
      await checkDocker();
      return;
    }
    if (servicesOnly) {
      await checkServices();
      return;
    }
    if (cliOnly) {
      await checkCli();
      return;
    }
    for (final test in [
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
      if (Platform.isLinux || Platform.isMacOS) 'test_system_sqlite',
    ]) {
      await step(test, [dart, 'test/retrieval/$test.dart']);
    }
    for (final hold in [false, true]) {
      await step(hold ? 'offline holdout' : 'offline development', [
        dart,
        'tool/retrieval/evaluate_repository.dart',
        if (hold) '--holdout',
      ], metrics: true);
    }
    await step('discovery runtime', [dart, 'test/delivery/test_discovery_runtime.dart']);
    await checkDocker();
    final ready = await checkServices();
    late bool compiled;
    late bool deps;
    if (sdk) {
      deps = true;
      compiled = await step('compile SDK index', [
        dart,
        'tool/retrieval/build_sdk_index.dart',
        binary,
      ]);
    } else {
      deps = await checkCli();
      final helper = '$root/tool/rag_index';
      final indexDeps = await step('index dependencies', get, cwd: helper);
      const unavailable = 'dependencies unavailable';
      await step(
        'index analysis',
        [dart, 'analyze', 'bin/index.dart'],
        cwd: helper,
        skip: indexDeps ? null : unavailable,
      );
      await step(
        'SQLite rollback',
        [dart, 'test/test_persist.dart'],
        cwd: helper,
        skip: indexDeps ? null : unavailable,
      );
      compiled = await step(
        'compile index',
        [dart, 'compile', 'exe', 'bin/index.dart', '-o', binary],
        cwd: helper,
        skip: indexDeps ? null : unavailable,
      );
    }
    final tested = await step('SQLite and AST integration', [
      dart,
      'test/retrieval/test_rag_models.dart',
      binary,
    ], skip: compiled ? null : 'no binary');
    final protocol = await step(
      sdk
          ? 'SDK repository protocol (loopback)'
          : 'Package repository protocol (loopback)',
      [
        dart,
        'test/retrieval/test_sdk_repository.dart',
        binary,
        if (!sdk && deps) '--worker',
      ],
      skip: tested ? null : 'index integration unavailable',
    );
    for (final suite in ['development', 'holdout']) {
      final skip = !args.contains('--live')
          ? 'use --live'
          : !ready
          ? 'service probe incomplete'
          : !deps || !protocol
          ? 'host or repository protocol unavailable'
          : !original.containsKey('DAI_RERANK_URL')
          ? 'missing DAI_RERANK_URL'
          : null;
      final command = [
        dart,
        sdk ? 'tool/retrieval/evaluate_live_sdk.dart' : 'tool/retrieval/evaluate_live_rag.dart',
        if (suite == 'holdout') '--holdout',
      ];
      await step(
        'live $suite',
        command,
        live: true,
        metrics: true,
        minutes: 60,
        skip: skip,
      );
      if (!compare) continue;
      final base = results.last['metrics'];
      await step(
        'adaptive $suite',
        [...command, '--adaptive'],
        live: true,
        metrics: true,
        minutes: 60,
        skip: skip ?? (base is Map ? null : 'standard evaluation unavailable'),
      );
      final candidate = results.last['metrics'];
      if (base is! Map || candidate is! Map) {
        record(
          'comparison $suite',
          skip != null ? 'skip' : 'fail',
          reason: skip ?? 'missing benchmark results',
        );
        continue;
      }
      try {
        final delta = retrievalDelta(base, candidate);
        final ok =
            base['passed'] == true &&
            candidate['passed'] == true &&
            passesDelta(delta);
        record('comparison $suite', ok ? 'pass' : 'fail', metrics: delta);
      } on FormatException catch (e) {
        record('comparison $suite', 'fail', reason: e.message);
      }
    }
  } catch (e) {
    record('setup', 'fail', reason: e.runtimeType.toString());
  } finally {
    temp.deleteSync(recursive: true);
    final failed = results.any((r) => r['status'] == 'fail');
    final incomplete = results.any((r) => r['status'] == 'skip');
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'commit': sha,
        'indexer': prepare || dockerOnly || servicesOnly || cliOnly
            ? 'none'
            : sdk
            ? 'sdk'
            : 'package',
        'scope': prepare
            ? 'packages'
            : dockerOnly
            ? 'docker'
            : servicesOnly
            ? 'services'
            : cliOnly
            ? 'cli'
            : 'repository',
        'platform': Platform.operatingSystem,
        'abi': Abi.current().toString(),
        if (apple) 'requiredSandboxAbi': 'linux_arm64',
        if (verifiedArmSandbox) 'verifiedSandboxAbi': 'linux_arm64',
        'dart': Platform.version.split(' ').first,
        'results': results,
        'complete': !incomplete && !failed,
      }),
    );
    exitCode = failed
        ? 1
        : incomplete
        ? 2
        : 0;
  }
}
