import 'dart:convert';
import 'dart:io';

import '../check.dart' show check;
import '../../cli/workflow.dart';

void reject(void Function() work) {
  try {
    work();
  } on FormatException catch (e) {
    check(!e.toString().contains('private'));
    return;
  }
  throw StateError('Expected validation failure');
}

void main() {
  final workflow = Workflow.read('examples/brief.json');
  check(workflow.plan(false).endsWith('final <- draft, review'));
  check(!workflow.plan(true).contains('prompt'));
  final step = {'id': 'one', 'prompt': 'private'};
  for (final rows in [
    [],
    [step, step],
    List.filled(13, step),
    [
      {...step, 'id': 'stdin'},
    ],
    [
      {...step, 'prompt': ' '},
    ],
    [
      {...step, 'tools': true},
    ],
    [
      {...step, 'needs': null},
    ],
    [
      {
        ...step,
        'needs': ['one'],
      },
    ],
    [
      {
        ...step,
        'needs': ['later'],
      },
      {...step, 'id': 'later'},
    ],
    [
      step,
      {
        ...step,
        'id': 'two',
        'needs': ['one', 'one'],
      },
    ],
  ]) {
    reject(() => Workflow.parse({'schema': 1, 'steps': rows}));
  }
  reject(
    () => Workflow.parse({
      'schema': 1.0,
      'steps': [step],
    }),
  );
  final dir = Directory.systemTemp.createTempSync();
  try {
    final file = File('${dir.path}/flow');
    for (final bytes in [
      utf8.encode('private'),
      [255],
      List.filled(65537, 32),
    ]) {
      file.writeAsBytesSync(bytes);
      reject(() => Workflow.read(file.path));
    }
    Link('${dir.path}/link').createSync(file.path);
    reject(() => Workflow.read('${dir.path}/link'));
  } finally {
    dir.deleteSync(recursive: true);
  }
  print('Offline workflow planning passed.');
}
