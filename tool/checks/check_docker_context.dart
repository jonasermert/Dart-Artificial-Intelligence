import 'dart:io';

/// Check this repository's literal COPY paths and deny-by-default allowlist.
/// Not a general Dockerfile parser. Keep this check independent of Pub.
void main() {
  final rules = File('.dockerignore')
      .readAsLinesSync()
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty && !s.startsWith('#'))
      .toList();
  if (rules.first != '**')
    throw StateError('Expected a restricted build context');
  final inputs = <String>{};
  for (final line in File('Dockerfile').readAsLinesSync()) {
    final words = line.trim().split(RegExp(r'\s+'));
    if (words.first.toUpperCase() != 'COPY' || words[1].startsWith('--from='))
      continue;
    for (final input in words.sublist(1, words.length - 1)) {
      inputs.add(input.replaceFirst(RegExp(r'^\./'), ''));
    }
  }
  final root = Directory.current.uri;
  final seen = <String>{};
  final errors = <String>[];
  final directive = RegExp(
    r"""^\s*(?:import|part|export)\s+['"]([^'"]+)""",
    multiLine: true,
  );
  void visit(Uri uri) {
    if (!uri.toString().startsWith(root.toString()))
      throw StateError('Source outside build context');
    final path = uri.toFilePath().substring(root.toFilePath().length);
    if (!seen.add(path)) return;
    if (!File(path).existsSync()) {
      errors.add('Missing source: $path');
      return;
    }
    var allowed = false;
    for (final rule in rules) {
      if (rule == '!$path') allowed = true;
      if (rule == path ||
          rule == '**' ||
          (rule.endsWith('/**') &&
              path.startsWith(rule.substring(0, rule.length - 2))))
        allowed = false;
    }
    if (!allowed) errors.add('Excluded by .dockerignore: $path');
    if (!inputs.any(
      (source) =>
          source == path || source.endsWith('/') && path.startsWith(source),
    )) {
      errors.add('Missing Dockerfile COPY: $path');
    }
    if (!path.endsWith('.dart')) return;
    for (final match in directive.allMatches(File(path).readAsStringSync())) {
      final ref = Uri.parse(match[1]!);
      if (ref.scheme == 'package' || ref.scheme == 'dart') continue;
      visit(uri.resolveUri(ref));
    }
  }

  for (final path in [
    'agent.dart',
    'tool/packaging/notices.dart',
    'LICENSE',
    'NOTICE',
    'docs/legal/THIRD_PARTY_LICENSES.md',
    'tool/packaging/stage_runtime.sh',
    'tool/packaging/runtime_manifest.sh',
    'tool/packaging/runtime_sources.sh',
    'pubspec.yaml',
    'pubspec.lock',
  ]) {
    visit(root.resolve(path));
  }
  if (errors.isNotEmpty) {
    stderr.writeln(errors.join('\n'));
    exitCode = 1;
  } else {
    print('Checked ${seen.length} local Docker build inputs.');
  }
}
