import 'dart:io';

import '../../cli/flutter_ai.dart';
import '../check.dart' show check;

Future<void> main(List<String> args) async {
  final dir = Directory.systemTemp.createTempSync();
  try {
    final root = dir.resolveSymbolicLinksSync();
    File('$root/pubspec.yaml')
        .writeAsStringSync('name: sample\nenvironment:\n  sdk: ^3.13.0\n');
    File('$root/.agents/skills/example/SKILL.md')
      ..createSync(recursive: true)
      ..writeAsStringSync('Test');
    Link('$root/.agents/skills/outside').createSync(Directory.systemTemp.path);
    check(skills(root).length == 1 && readSkill(root, 'example') == 'Test');
    if (args.isNotEmpty) {
      final m = await dartServer(root, args: args, confirm: (_) => true);
      try {
        print(m.names.values.join(', '));
        check(m.names.containsValue('analyze_files'));
        final result = await m
            .send('tools/call', {
              'name': 'analyze_files',
              'arguments': <String, dynamic>{},
            })
            .timeout(const Duration(seconds: 45));
        print(result);
        check(result['isError'] != true);
      } finally {
        m.close();
      }
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
}
