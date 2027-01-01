import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/chat/chat_profile.dart';

void check(bool value) {
  if (!value) throw StateError('Profile check failed');
}

Future<void> main(List<String> args) async {
  if (args.isNotEmpty && (args.length != 1 || args.single != '--sdk-only')) {
    stderr.writeln('Usage: dart test/sessions/test_profiles.dart [--sdk-only]');
    exitCode = 64;
    return;
  }
  final defaults = ChatProfile.parse('{"schema":1}');
  check(
    defaults.model == null &&
        !defaults.stream &&
        !defaults.readOnly &&
        !defaults.team,
  );
  for (final raw in [
    '[]',
    '{}',
    '{"schema":1.0}',
    '{"schema":2}',
    for (final item in [
      '"dir":"."',
      '"write":true',
      '"provider":"openai"',
      '"apiKey":"secret"',
      '"readOnly":"yes"',
      '"model":null',
      '"model":"--flag"',
      '"team":0',
      '"stream":[]',
    ])
      '{"schema":1,$item}',
  ]) {
    try {
      ChatProfile.parse(raw);
      throw StateError('Accepted malformed profile');
    } on FormatException {
      /* expected */
    }
  }
  final tmp = Directory.systemTemp.createTempSync('profile test ');
  try {
    final path = '${tmp.path}/review.json';
    final file = File(path);
    Future<void> rejectFile(String candidate) async {
      try {
        await ChatProfile.load(candidate);
        throw StateError('Invalid profile file accepted');
      } on FormatException {
        // Expected a validation failure, not a filesystem exception.
      }
    }

    const valid = '{"schema":1}';
    final boundary = valid.padRight(16384);
    file.writeAsStringSync(boundary);
    check((await ChatProfile.load(path)).model == null);
    file.writeAsStringSync('$boundary ');
    await rejectFile(path);
    file.writeAsBytesSync([...utf8.encode(valid), 0xff]);
    await rejectFile(path);
    await rejectFile(tmp.path);
    File('examples/review.json').copySync(path);
    final review = await ChatProfile.load(path);
    check(
      review.model == 'qwen3:4b' &&
          review.readOnly &&
          review.stream &&
          review.team,
    );
    if (Platform.isLinux || Platform.isMacOS) {
      final link = Link('${tmp.path}/alias.json')..createSync(path);
      await rejectFile(link.path);
    }
    if (args.isNotEmpty) {
      print('Profile parsing and file checks passed. CLI previews skipped.');
      return;
    }
    Future<Map> preview(
      String dir,
      List<String> flags, {
      bool reject = false,
    }) async {
      final result = await Process.run(Platform.resolvedExecutable, [
        'agent.dart',
        '--plan',
        '--profile',
        path,
        '--dir',
        dir,
        ...flags,
      ]);
      check((result.exitCode != 0) == reject);
      if (reject) return {};
      check(!result.stdout.toString().contains(path));
      return jsonDecode(result.stdout);
    }

    final plan = await preview('.', []);
    check(
      plan['profile'] && plan['team'] && plan['stream'] && plan['readOnly'],
    );
    check(plan['model'] == 'qwen3:4b' && plan['tools'].length == 3);
    check(jsonEncode(plan) == jsonEncode(await preview(tmp.path, [])));
    check((await preview('.', ['--model', 'override']))['model'] == 'override');
    await preview('.', ['--write'], reject: true);
    await preview('.', ['--provider', 'openai'], reject: true);
    await preview('.', ['--profile', path], reject: true);
    file.writeAsStringSync('{"schema":1,"readOnly":false}');
    check((await preview('.', ['--read-only']))['readOnly']);
    print('Portable profile tests passed.');
  } finally {
    tmp.deleteSync(recursive: true);
  }
}
