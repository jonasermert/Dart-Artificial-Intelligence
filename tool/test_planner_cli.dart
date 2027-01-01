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

  const file = '$folder/windows.json';
  Future<dynamic> query(String action, List<String> args) async =>
      jsonDecode(await run(['schedule', action, ...args]));
  check((await query('effort', [folder]))['minutes'] == 90);
  check((await query('windows', [file]))['minutes'] == 90);
  check((await query('plan', [folder, file]))['slots'].first['line'] == 5);
  check((await query('risks', [folder, file]))['late'].isEmpty);
  check((await query('compare', [folder, file, file]))['moved'].isEmpty);
  await run(['schedule', 'windows', '$folder/sources.json'], fail: true);
  await run(['schedule', 'batch', folder, file, '2027-02-29'], fail: true);
  check(
    (await run(['schedule', 'markdown', folder, file]))
        .contains('Unscheduled (0)'),
  );
  final calendar = await run(['schedule', 'calendar', folder, file]);
  check(
    calendar.endsWith('END:VCALENDAR\r\n') &&
        'BEGIN:VEVENT'.allMatches(calendar).length == 3 &&
        calendar.contains('DTEND:20270109T143000'),
  );
  final tmp = Directory.systemTemp.createTempSync();
  try {
    final file = File('${tmp.path}/batch.json')
      ..writeAsStringSync(
        await run([
          'schedule',
          'batch',
          folder,
          '$folder/windows.json',
          '2027-01-08',
        ]),
      );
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
  print('Planner CLI, calendar and prompt batch checks passed.');
}
