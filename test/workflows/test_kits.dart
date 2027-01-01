import 'dart:io';

import '../check.dart' show check;
import '../../cli/batch.dart';
import '../../cli/workflow.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  try {
    for (final kind in ['summary', 'decision', 'summary']) {
      final path = await workflowCommand(['init', kind, dir.path]);
      final report = await evaluateWorkflow(
        '$path/workflow.json',
        '$path/cases.jsonl',
        checkOnly: true,
      );
      check(report['total'] == 2);
    }
    try {
      createKit('unknown', dir);
      throw StateError('Unknown kit');
    } on FormatException {
      check(dir.listSync().length == 3);
    }
    print('Starter kits passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
