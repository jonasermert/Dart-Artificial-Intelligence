import 'dart:convert';
import 'dart:io';

import '../test/check.dart' show check;

Future<void> main(List<String> args) async {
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

  final tmp = Directory.systemTemp.createTempSync();
  try {
    final dir = tmp.path;
    final manifest = File('$dir/sources.json')
      ..writeAsStringSync('{"schema":1,"files":["note.md"]}');
    const original =
        '# 2027-01-08 · Trial\n## Decisions\n- Work offline.\n## Actions\n- [ ] Plan !high\n- [x] Read';
    final note = File('$dir/note.md')..writeAsStringSync(original);
    File('$dir/other.md').writeAsStringSync('Unlisted');
    Future<dynamic> query(
      String action, [
      List<String> rest = const [],
    ]) async => jsonDecode(await run(['journal', action, dir, ...rest]));
    check((await query('list')).single['title'] == 'Trial');
    check((await query('show', ['note.md']))['notes'].length == 3);
    check((await query('find', ['OFFLINE']))['hits'].single['line'] == 3);
    check((await query('decisions', ['2027-01-08', '2027-01-08'])).length == 1);
    check((await query('actions')).single['line'] == 5);
    check((await query('audit'))['missing']['note.md'].contains('Limits'));
    check(
      (await run(['journal', 'handoff', dir])).contains('Open actions (1)'),
    );
    await run(['journal', 'show', dir, 'other.md'], fail: true);
    await run(['journal', 'batch', dir, '21'], fail: true);
    final file = File('$dir/batch.json')
      ..writeAsStringSync(jsonEncode(await query('batch', ['1'])));
    final result = jsonDecode(
      await run([
        'prompt',
        'batch',
        'inspect',
        'examples/prompts/next-step.prompt.json',
        file.path,
      ]),
    );
    check(result['requests'] == 1 && note.readAsStringSync() == original);
    manifest.writeAsStringSync('{"schema":1,"files":["../note.md"]}');
    await run(['journal', 'list', dir], fail: true);
  } finally {
    tmp.deleteSync(recursive: true);
  }
  print('Journal CLI, manifest boundaries and prompt inspection passed.');
}
