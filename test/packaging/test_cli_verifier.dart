import 'dart:convert';
import 'dart:io';

import '../../tool/checks/pub_diagnostic.dart';

/// Exercise orchestration with a tiny local package. The real CLI still
/// needs its own dependencies and the package profile's command checks.
Future<void> main() async {
  final root = Directory.systemTemp.createTempSync('dai-cli-fixture-');
  final verifier = File('tool/verify_rag.dart').absolute.path;
  final env = {...Platform.environment, 'PUB_CACHE': '${root.path}/cache'}
    ..removeWhere((k, v) => k.startsWith('GIT_'));
  Future<ProcessResult> run(String exe, List<String> args) => Process.run(
    exe,
    args,
    environment: env,
    includeParentEnvironment: false,
    workingDirectory: root.path,
  );
  Future<void> git(List<String> args) async {
    final result = await run('git', args);
    if (result.exitCode != 0) throw StateError('Git fixture failed');
  }

  void write(String path, String content) => File('${root.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
  try {
    await git(['init', '-q']);
    write('pubspec.yaml', 'name: example\nenvironment:\n  sdk: ^3.13.0\n');
    write('agent.dart', "void main()=>print('compiled');");
    write('test/delivery/test_compiled_delivery.dart', """
import 'dart:io';
Future<void> main(List<String> args)async{
 final result=await Process.run(args.single,[]);
 if(result.exitCode!=0||result.stdout!='compiled\\n')exitCode=1;
}
""");
    write('test/delivery/test_worker_retries.dart', 'void main(){}');
    write(
      'tool/rag_index/pubspec.yaml',
      'name: fixture_index\nenvironment:\n  sdk: ^3.13.0\n',
    );
    Future<void> snapshot() async {
      await git(['add', 'agent.dart', 'pubspec.yaml', 'tool', 'test']);
      await git([
        '-c',
        'user.name=Fixture',
        '-c',
        'user.email=test@example.invalid',
        'commit',
        '--no-gpg-sign',
        '-qm',
        'snapshot',
      ]);
    }

    await snapshot();
    Future<void> checkCache(bool available) async {
      final result = await run(Platform.resolvedExecutable, [
        verifier,
        '--prepare-packages',
        '--offline',
      ]);
      final report = jsonDecode(result.stdout);
      final rows = {
        for (final row in report['results']) row['test']: row['status'],
      };
      if (result.exitCode != (available ? 0 : 1) ||
          report['scope'] != 'packages' ||
          report['indexer'] != 'none' ||
          report['complete'] != available ||
          rows.length != 6 ||
          rows['host dependencies'] != (available ? 'pass' : 'fail') ||
          rows['host offline replay'] != (available ? 'pass' : 'skip') ||
          rows['index offline replay'] != 'pass' ||
          File('${root.path}/pubspec.lock').existsSync() ||
          File('${root.path}/tool/rag_index/pubspec.lock').existsSync()) {
        throw StateError(
          'Unexpected cache check: ${result.stdout} ${result.stderr}',
        );
      }
    }

    await checkCache(true);
    env['DAI_VERIFY_COMMIT'] = '0' * 40;
    final moved = await run(Platform.resolvedExecutable, [
      verifier,
      '--cli-only',
      '--offline',
    ]);
    final stale = jsonDecode(moved.stdout);
    if (moved.exitCode != 1 ||
        stale['complete'] != false ||
        stale['results'].single['test'] != 'checkout') {
      throw StateError('Changed checkout accepted');
    }
    env['DAI_VERIFY_COMMIT'] = stale['commit'];
    final locks = Directory('${root.path}/prepared')..createSync();
    env['DAI_PREPARED_LOCKS'] = locks.path;
    await checkCache(true);
    final indexLock = File('${locks.path}/${stale['commit']}-index.lock');
    final hostLock = File('${locks.path}/${stale['commit']}-host.lock');
    if (!hostLock.existsSync() || !indexLock.existsSync()) {
      throw StateError('Expected prepared locks for both packages');
    }
    indexLock.deleteSync();
    final missing = await run(Platform.resolvedExecutable, [
      verifier,
      '--offline',
    ]);
    final failed = jsonDecode(missing.stdout);
    if (missing.exitCode != 1 ||
        failed['results'].last['test'] != 'package locks' ||
        failed['complete'] != false)
      throw StateError('Missing index lock accepted');
    write('agent.dart', 'invalid uncommitted Dart');
    for (final success in [true, false]) {
      if (!success) {
        env.remove('DAI_VERIFY_COMMIT');
        env.remove('DAI_PREPARED_LOCKS');
        await snapshot();
      }
      final result = await run(Platform.resolvedExecutable, [
        verifier,
        '--cli-only',
        '--offline',
      ]);
      final data = jsonDecode(result.stdout);
      final checks = {
        for (final row in data['results']) row['test']: row['status'],
      };
      if (result.exitCode != (success ? 0 : 1) ||
          data['scope'] != 'cli' ||
          data['indexer'] != 'none' ||
          data['complete'] != success ||
          checks.length != 6 ||
          checks['compile CLI'] != (success ? 'pass' : 'fail') ||
          checks['compiled CLI commands'] != (success ? 'pass' : 'skip') ||
          checks['worker retries'] != 'pass') {
        throw StateError(
          'Unexpected CLI verification: ${result.stdout} ${result.stderr}',
        );
      }
    }
    final tls = PubDiagnostic(offline: false)
      ..add('https://private.invalid/secret got T', stderr: true)
      ..add('LS error trying to find package', stderr: true)
      ..add('version solving failed', stderr: false);
    if (tls.reason != 'pub_tls')
      throw StateError('Expected sanitized TLS reason');
    write(
      'pubspec.yaml',
      'name: example\nenvironment:\n  sdk: ^3.13.0\ndependencies:\n  missing_fixture_package: 1.0.0\n',
    );
    await snapshot();
    final unavailable = await run(Platform.resolvedExecutable, [
      verifier,
      '--cli-only',
      '--offline',
    ]);
    await checkCache(false);
    final failure = jsonDecode(unavailable.stdout);
    final deps = (failure['results'] as List).singleWhere(
      (r) => r['test'] == 'host dependencies',
    );
    if (unavailable.exitCode != 1 ||
        ![
          'pub_cache_miss',
          'pub_offline_resolution',
        ].contains(deps['reason']) ||
        unavailable.stdout.contains('missing_fixture_package'))
      throw StateError('Missing offline diagnosis');
    final invalid = await run(Platform.resolvedExecutable, [
      verifier,
      '--cli-only',
      '--live',
    ]);
    if (invalid.exitCode != 64) throw StateError('Accepted unrelated flags');
    print(
      'CLI verifier checked a native fixture build, broken source and invalid flags.',
    );
  } finally {
    root.deleteSync(recursive: true);
  }
}
