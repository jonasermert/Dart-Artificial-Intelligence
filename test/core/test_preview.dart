import 'dart:convert';
import 'dart:io';

import '../../agent.dart' show Agent;

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main() async {
  final home = Directory.systemTemp.createTempSync('private-preview-');
  try {
    Future<String> run(List<String> args, {bool fail = false}) async {
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['agent.dart', '--plan', ...args],
        environment: {'HOME': home.path},
      );
      check((result.exitCode != 0) == fail, '$args ${result.stderr}');
      return result.stdout as String;
    }

    final raw = await run([
      '--dir',
      home.path,
      '--read-only',
      'private-prompt',
    ]);
    final plan = jsonDecode(raw);
    check(
      plan['readOnly'] &&
          plan['tools'].join(',') == 'local_time,list_files,read_file',
      raw,
    );
    check(
      !raw.contains(home.path) && !raw.contains('private-prompt'),
      'leaked input',
    );
    final pending = await run([
      '--mcp',
      'missing.json',
      '--skill',
      'missing.md',
      '--session',
      'private_session',
      '--write',
      '--dir',
      home.path,
    ]);
    check(
      !pending.contains('private_session') &&
          jsonDecode(pending)['pendingServers'].single == 'mcp' &&
          jsonDecode(pending)['tools'].contains('write_file'),
      pending,
    );
    check(
      !Directory('${home.path}/.dai').existsSync(),
      'preview touched storage',
    );
    for (final args in [
      ['--write'],
      ['--git'],
      ['--web'],
      ['--flutter'],
      ['--github', 'ORG/REPO'],
      ['--ssh', 'host'],
      ['--session', 'test'],
      ['--plugin', 'test.dart'],
      ['--mcp', 'cfg.json'],
      ['--search', 'query'],
      ['--demo'],
    ]) {
      await run(['--dir', home.path, '--read-only', ...args], fail: true);
    }
    await run(['--dir', '--read-only'], fail: true);
    final agent = Agent(
      home.path,
      'test',
      false,
      confirm: (_) => throw StateError('unexpected prompt'),
    )..processes = false;
    for (final name in [
      'write_file',
      'run_command',
      'read_pdf',
      'git_change',
    ]) {
      check(
        await agent.execute(name, {
              'command': 'dart analyze',
              'path': 'probe',
              'content': 'test',
            }) ==
            'Gesperrt.',
        name,
      );
    }
    print('Preview and read-only tests passed.');
  } finally {
    home.deleteSync(recursive: true);
  }
}
