import '../agent.dart';

import 'dart:io';

void check(bool value) {
  if (!value) throw StateError('Test fehlgeschlagen');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  try {
    final root = dir.resolveSymbolicLinksSync();
    Directory('$root/sub').createSync();
    Link('$root/link').createSync(Directory.systemTemp.path);
    final chat = Agent(null, 'test', false);
    final reader = Agent(root, 'test', false);
    final writer = Agent(root, 'test', true, confirm: (_) => true);
    final denied = Agent(root, 'test', true, confirm: (_) => false);
    final args = {'path': 'sub/test 1.md', 'content': 'Hallo'};
    check(await chat.execute('list_files', {'path': '.'}) == 'Gesperrt.');
    check(await reader.execute('write_file', args) == 'Gesperrt.');
    check(await writer.execute('write_file', args) == 'Gespeichert.');
    check(
      await denied.execute('write_file', {...args, 'content': 'Nein'}) ==
          'Abgelehnt.',
    );
    check(await reader.execute('read_file', args) == 'Hallo');
    for (final path in [
      '../datei',
      'link/test',
      '.env',
      '/etc/passwd',
      'sub/../test',
    ]) {
      check(await writer.execute('read_file', {'path': path}) == 'Gesperrt.');
    }
    check(
      await writer.execute('run_command', {'command': 'dart run'}) ==
          'Gesperrt.',
    );
    await chat.run(
      'Hallo',
      backend: (m) async => {'role': 'assistant', 'content': 'Tag'},
    );
    await chat.run(
      'Weiter',
      backend: (m) async {
        check(m[2]['content'] == 'Tag');
        return {'role': 'assistant', 'content': 'OK'};
      },
    );
    print('Tests erfolgreich.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
