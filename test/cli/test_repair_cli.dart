import 'dart:convert';
import 'dart:io';

import '../prompts/test_prompt.dart' show check;

Future<void> main(List<String> args) async {
  Future<dynamic> run(List<String> cmd, {bool fail = false}) async {
    final result = await Process.run(args.first, [
      ...args.skip(1),
      'repair',
      ...cmd,
    ]);
    if (fail) {
      check(result.exitCode != 0);
      return null;
    }
    if (result.exitCode != 0)
      throw StateError('${cmd.first} failed: ${result.stderr}');
    return jsonDecode(result.stdout);
  }

  final root = Directory.systemTemp.createTempSync('repair cli ');
  try {
    final src = Directory('${root.path}/docs')..createSync();
    for (final file in Directory(
      'examples/links/after',
    ).listSync().whereType<File>()) {
      file.copySync('${src.path}/${file.uri.pathSegments.last}');
    }
    final dir = src.path;
    final input = [dir, 'examples/links/repairs.json'];
    check((await run(['list', dir])).length == 2);
    check((await run(['targets', dir, 'guide.md'])).last == 'guide.md#setup');
    check((await run(['suggest', dir, '2'])).first == 'guide.md#setup');
    check((await run(['preview', dir, '2', 'guide.md#setup']))['line'] == 2);
    check((await run(['plan', ...input]))['remaining'] == 0);
    final token =
        (await run(['review', ...input, root.path]))['approval'] as String;
    final save = ['save', ...input, root.path, '--approve', token];
    await run(['save', ...input, dir, '--approve', token], fail: true);
    final copy = (await run(save))['directory'] as String;
    final verify = ['verify', ...input, copy, '--approve', token];
    check((await run(verify))['valid']);
    check(
      (await run(['list', dir])).length == 2 &&
          (await run(['list', copy])).isEmpty,
    );
    File('$copy/notes.md').writeAsStringSync('changed');
    await run(verify, fail: true);
    File('$dir/notes.md').writeAsStringSync('unrelated change');
    await run(save, fail: true);
    check(root.listSync().length == 2);
    print(
      'Repair CLI passed including changed parent, stale approval and tampered copy.',
    );
  } finally {
    root.deleteSync(recursive: true);
  }
}
