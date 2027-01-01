import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import '../../tool/checks/docker_readiness.dart';

/// The dry-run switch must never count as evidence for container execution.
Future<void> main() async {
  await testReadiness();
  Future<ProcessResult> verify(List<String> flags) => Process.run(
    Platform.resolvedExecutable,
    ['tool/verify_rag.dart', '--docker-only', ...flags],
    environment: {'DAI_DOCKER_IMAGE': '--check-mounts'},
  );
  for (final flag in [
    '--live',
    '--services-only',
    '--cli-only',
    '--sdk',
    if (Abi.current() != Abi.macosArm64) '--require-apple-silicon',
  ]) {
    if ((await verify([flag])).exitCode != 64)
      throw StateError('Accepted $flag');
  }
  final result = await verify([]);
  final report = jsonDecode(result.stdout);
  final rows = report['results'] as List;
  if (result.exitCode != 1 ||
      report['scope'] != 'docker' ||
      report['indexer'] != 'none' ||
      report['complete'] != false ||
      rows.last['test'] != 'Docker sandbox' ||
      rows.last['status'] != 'fail' ||
      rows.last['reason'] != 'invalid DAI_DOCKER_IMAGE' ||
      rows.take(rows.length - 1).any((row) => row['status'] != 'pass')) {
    throw StateError(
      'Unexpected Docker verification: ${result.stdout} ${result.stderr}',
    );
  }
}

Future<void> testReadiness() async {
  for (final (arch, platform, arm, expected) in [
    ('aarch64', 'linux/arm64', true, null),
    ('arm64', 'linux/arm64', true, null),
    ('x86_64', 'linux/amd64', false, null),
    (null, null, false, DockerIssue.daemon),
    ('arm64', null, true, DockerIssue.image),
    ('arm64', 'linux/amd64', true, DockerIssue.imageArch),
    ('x86_64', null, true, DockerIssue.daemonArch),
  ]) {
    var calls = 0;
    final issue = await dockerReadiness('dart:stable', arm, (args) async {
      calls++;
      if (calls == 1 && args.first == 'info') return arch;
      if (calls == 2 &&
          args.first == 'image' &&
          args[1] == 'inspect' &&
          args.last == 'dart:stable')
        return platform;
      throw StateError('Unexpected Docker operation');
    });
    final early =
        expected == DockerIssue.daemon || expected == DockerIssue.daemonArch;
    if (issue != expected || calls != (early ? 1 : 2))
      throw StateError('Unexpected result $issue for $arch $platform');
  }
  final timeout = await dockerReadiness(
    "dart:stable",
    false,
    (_) async => throw TimeoutException("fixture"),
  );
  if (timeout != DockerIssue.timeout) throw StateError("Expected timeout");
  final absent = await dockerReadiness(
    'dart:stable',
    false,
    (args) async => throw ProcessException('docker', args),
  );
  if (absent != DockerIssue.cli)
    throw StateError('Expected missing Docker CLI');
}
