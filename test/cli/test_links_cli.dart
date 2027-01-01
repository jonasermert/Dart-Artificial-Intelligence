import 'dart:convert';
import 'dart:io';

import '../prompts/test_prompt.dart' show check;

Future<void> main(List<String> args) async {
  const a = 'examples/links/before', b = 'examples/links/after';
  Future<dynamic> run(List<String> cmd, {int expected = 0}) async {
    final result = await Process.run(args.first, [
      ...args.skip(1),
      'links',
      ...cmd,
    ]);
    if (result.exitCode != expected)
      throw StateError(
        'Unexpected status for $cmd: ${result.exitCode} ${result.stderr}',
      );
    return jsonDecode(result.stdout);
  }

  check((await run(['check', a]))['broken'] == 0);
  final report = await run(['check', b], expected: 1);
  check(report['broken'] == 2 && !report.toString().contains('old.md'));
  check((await run(['delta', a, b]))['new'].length == 2);
  check(
    (await run(['route', a, 'index.md', 'guide.md'])).join('/') ==
        'index.md/guide.md',
  );
  check((await run(['unreachable', b, 'index.md'])).length == 2);
  check(
    (await run(['incoming', b, 'guide.md'])).single['reason'] ==
        'missing-heading',
  );
  check((await run(['missing', b])).single['target'] == 'old.md');
  check((await run(['audit', a])).isEmpty);
  check((await run(['index', a])).length == 2);
  print('All eight link commands and both check statuses passed.');
}
