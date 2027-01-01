import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/retrieval/project_memory.dart';

/// Run a freshly compiled CLI outside the checkout with synthetic data only.
/// No model, Docker daemon or GitHub account is needed for these commands.
Future<void> main(List<String> args) async {
  final exe = File(args.single).absolute.path;
  final dir = Directory.systemTemp.createTempSync('dai-cli-test-');
  try {
    final env = {
      'HOME': dir.path,
      'DAI_MEMORY_DIR': dir.path,
      'PATH': Platform.environment['PATH'] ?? '',
    };
    Future<String> run(List<String> command, {bool reject = false}) async {
      final r = await Process.run(
        exe,
        command,
        workingDirectory: dir.path,
        environment: env,
        includeParentEnvironment: false,
      );
      if (r.exitCode != (reject ? 1 : 0)) {
        throw StateError(
          'Unexpected CLI exit ${r.exitCode} for ${command.first}',
        );
      }
      return (r.stdout as String).trim();
    }

    if (!(await run(['--version'])).startsWith('dai '))
      throw StateError('CLI version missing');
    final help = await run(['delivery', 'auto', '--help']);
    if (!help.contains('--resume') || !help.contains('--checkpoint'))
      throw StateError('Preview options unavailable');
    await run(['doctor', '--delivery', '--invalid'], reject: true);
    const issue = {
      'id': 'session',
      'title': 'Token rotation',
      'acceptance': 'Invalidate old token',
      'priority': 1,
      'needs': <String>[],
    };
    final queue = File('${dir.path}/queue.json')
      ..writeAsStringSync(
        jsonEncode({
          'schema': 1,
          'issues': [issue],
          'events': [],
        }),
      );
    final ready = jsonDecode(await run(['delivery', 'ready', queue.path]));
    if (ready is! List || ready.single['id'] != 'session')
      throw StateError('Queue handling failed');
    const repo = 'example/project';
    final memory = ProjectMemory.open(repo, directory: dir.path)!;
    memory.remember(issue, 'a' * 40, ['lib/session.dart'], 1);
    final hits = jsonDecode(await run(['memory', 'search', repo, 'rotation']));
    if (hits is! List || hits.single['paths'].single != 'lib/session.dart')
      throw StateError('Memory search failed');
    await run(['memory', 'forget', repo, 'session']);
    final rows = jsonDecode(await run(['memory', 'list', repo]));
    if (rows is! List || rows.isNotEmpty || memory.read().isNotEmpty)
      throw StateError('Memory removal failed');
    print('Compiled delivery CLI checks passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
