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
    final parent = tmp.path;
    final file = File('$parent/draft.md');
    final path = file.path;
    Future<dynamic> query(List<String> cmd) async =>
        jsonDecode(await run(['capture', ...cmd]));
    final template = await run(['capture', 'template', '2027-01-08', 'Trial']);
    file.writeAsStringSync(template);
    await run(['capture', 'validate', path], fail: true);
    final source = template.replaceAll('<replace>', 'Review');
    file.writeAsStringSync(
      source.replaceFirst('Trial', 'person@example.invalid'),
    );
    final findings = await query(['scan', path]);
    check(
      findings.single['category'] == 'email' &&
          !findings.toString().contains('person'),
    );
    final masked = await run(['capture', 'mask', path]);
    check(masked.contains('[withheld]') && !masked.contains('person'));
    file.writeAsStringSync(source);
    check((await query(['validate', path]))['open'] == 1);
    final digest = (await query(['plan', path]))['approval'] as String;
    final dir =
        (await query(['save', path, parent, '--approve', digest]))['directory']
            as String;
    check((await query(['verify', dir, digest]))['sessions'] == 1);
    check(
      (await run(['capture', 'review', dir]))
          .contains('Potential findings (0)'),
    );
    file.writeAsStringSync(source.replaceFirst('Trial', 'Updated'));
    await run([
      'capture',
      'save',
      path,
      parent,
      '--approve',
      digest,
    ], fail: true);
    final next = (await query(['plan', path, dir]))['approval'] as String;
    final newDir =
        (await query([
              'extend',
              path,
              dir,
              parent,
              '--approve',
              next,
            ]))['directory']
            as String;
    check((await query(['verify', newDir, next]))['sessions'] == 2);
    check((await query(['verify', dir, digest]))['sessions'] == 1);
    File('$newDir/extra.txt').writeAsStringSync('extra');
    await run(['capture', 'verify', newDir, next], fail: true);
  } finally {
    tmp.deleteSync(recursive: true);
  }
  print('Capture CLI, privacy, approval and journal copy checks passed.');
}
