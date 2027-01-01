import 'dart:io';

// Parse only Pub's generated lockfile layout, without fetching dependencies.
void main() {
  final locked = <String>{};
  for (final root in [
    '.',
    'desktop',
    'automation',
    'eval_dashboard',
    'marketplace',
    'tool/rag_index',
  ]) {
    final lock = File('$root/pubspec.lock').readAsStringSync();
    final entries = RegExp(
      r'^  ([a-z0-9_]+):\s*\n((?:    [^\n]*\n)+)',
      multiLine: true,
    );
    var count = 0;
    for (final entry in entries.allMatches(lock)) {
      final body = entry[2]!;
      if (!body.contains('    source: hosted')) continue;
      final version = RegExp(r'    version: "([^"]+)"').firstMatch(body);
      if (version == null || !body.contains('url: "https://pub.dev"')) {
        throw StateError('Review source or version of ${entry[1]} in $root');
      }
      locked.add('${entry[1]}@${version[1]}');
      count++;
    }
    if (count == 0 || count != 'source: hosted'.allMatches(lock).length) {
      throw StateError('Unexpected lockfile format in $root');
    }
  }
  final inventory = File('docs/legal/THIRD_PARTY_LICENSES.md').readAsStringSync();
  final listed = RegExp(
    r'^\| \[([^\]]+@[^\]]+)\]',
    multiLine: true,
  ).allMatches(inventory).map((m) => m[1]!).toSet();
  final missing = locked.difference(listed);
  final stale = listed.difference(locked);
  if (missing.isNotEmpty || stale.isNotEmpty) {
    throw StateError(
      'Review dependency licenses. Missing $missing, stale $stale',
    );
  }
  for (final name in ['LICENSE', 'NOTICE']) {
    final text = File(name).readAsStringSync();
    if (text.isEmpty ||
        File('packages/dart_evals/$name').readAsStringSync() != text) {
      throw StateError('Check dart_evals $name against the root copy');
    }
  }
  print('Checked ${locked.length} hosted package versions.');
}
