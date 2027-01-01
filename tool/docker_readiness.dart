import 'dart:async';
import 'dart:io';

enum DockerIssue {
  cli(127, 'Docker CLI unavailable'),
  daemon(125, 'Docker daemon unavailable'),
  image(126, 'Local SDK image inspection failed'),
  daemonArch(123, 'Expected ARM64 Docker daemon'),
  imageArch(122, 'Expected Linux ARM64 SDK image'),
  timeout(124, 'Docker readiness check timed out');

  const DockerIssue(this.code, this.reason);
  final int code;
  final String reason;
}

/// Inspect the selected Docker context without pulling images or starting containers.
Future<DockerIssue?> dockerReadiness(
  String image,
  bool arm,
  Future<String?> Function(List<String>) inspect,
) async {
  try {
    final arch = (await inspect(['info', '--format', '{{.Architecture}}']))
        ?.trim();
    if (arch == null || arch.isEmpty) return DockerIssue.daemon;
    if (arm && !{'arm64', 'aarch64'}.contains(arch))
      return DockerIssue.daemonArch;
    final platform = (await inspect([
      'image',
      'inspect',
      '--format',
      '{{.Os}}/{{.Architecture}}',
      image,
    ]))?.trim();
    if (platform == null || platform.isEmpty) return DockerIssue.image;
    if (arm && platform != 'linux/arm64') return DockerIssue.imageArch;
    return null;
  } on ProcessException {
    return DockerIssue.cli;
  } on TimeoutException {
    return DockerIssue.timeout;
  }
}
