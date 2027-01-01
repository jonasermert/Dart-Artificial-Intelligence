import 'dart:convert';
import 'dart:io';

import '../test/check.dart' show check;

Future<void> main(List<String> args) async {
  const folder = 'examples/agenda';
  final original = File('$folder/notes.md').readAsStringSync();
  Future<String> run(List<String> cmd, {bool fail = false}) async {
    final r = await Process.run(
      args.first,
      [...args.skip(1), ...cmd],
      environment: {'DAI_OLLAMA_URL': 'invalid'},
    );
    if ((r.exitCode != 0) != fail)
      throw StateError('Unexpected CLI result for ${cmd.first}');
    return r.stdout;
  }

  Future<dynamic> query(String action, [String? value]) async => jsonDecode(
    await run(['agenda', action, folder, if (value != null) value]),
  );
  check((await query('list')).length == 4);
  check((await query('plan')).first['priority'] == 'high');
  check((await query('tag', 'study')).single['line'] == 5);
  check((await query('stats', '2027-01-09'))['overdue'] == 1);
  check((await query('due', '2027-01-08')).single['line'] == 3);
  await run(['agenda', 'due', folder, '2027-02-29'], fail: true);
  check((await run(['agenda', 'markdown', folder])).contains('Open tasks (3)'));
  final calendar = await run(['agenda', 'calendar', folder]);
  check(
    calendar.endsWith('END:VCALENDAR\r\n') &&
        'BEGIN:VEVENT'.allMatches(calendar).length == 2,
  );
  final tmp = Directory.systemTemp.createTempSync();
  try {
    final file = File('${tmp.path}/batch.json')
      ..writeAsStringSync(await run(['agenda', 'batch', folder, '2']));
    final inspection = jsonDecode(
      await run([
        'prompt',
        'batch',
        'inspect',
        'examples/prompts/next-step.prompt.json',
        file.path,
      ]),
    );
    check(inspection['requests'] == 2);
    check(File('$folder/notes.md').readAsStringSync() == original);
  } finally {
    tmp.deleteSync(recursive: true);
  }
  print('Agenda CLI, calendar and prompt batch checks passed.');
}
