import 'dart:convert';
import 'dart:io';

import '../../cli/delivery/worker_runtime.dart';
import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/delivery/delivery.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('prp-');
  try {
    final plan = jsonDecode(
      File('examples/pocock/plan.json').readAsStringSync(),
    );
    final first = plan['slices'].single;
    final second = {
      ...first as Map,
      'id': 'next',
      'needs': ['count'],
    };
    final input = File('${dir.path}/plan');
    final state = File('${dir.path}/queue');
    String compile(dynamic data) {
      input.writeAsStringSync(jsonEncode(data));
      return deliveryCommand(['prp', input.path]);
    }

    void reject(dynamic data) {
      try {
        compile(data);
      } on FormatException {
        return;
      }
      throw StateError('Unexpected PRP acceptance.');
    }

    reject({
      ...plan as Map,
      'events': [{}],
    });
    reject({...plan, 'example': ' '});
    reject({...plan, 'commit': 'main'});
    reject({
      ...plan,
      'slices': [second, first],
    });
    reject({
      ...plan,
      'slices': [first, first],
    });
    reject({
      ...plan,
      'slices': [
        {...first, 'red': ''},
      ],
    });
    reject({
      ...plan,
      'scope': 'a' * 35000,
      'slices': [first, second],
    });
    state.writeAsStringSync(
      compile({
        ...plan,
        'slices': [first, second],
      }),
    );
    final ready = jsonDecode(deliveryCommand(['ready', state.path])).single;
    if (ready['id'] != 'count' ||
        ready['prp']['red'] != first['red'] ||
        ready['prp']['limits'] != plan['limits']) {
      throw StateError('Context or dependency lost.');
    }
    final config = File('examples/worker/config.json');
    for (final mismatch in ['repository', 'commit']) {
      state.writeAsStringSync(
        compile({
          ...plan,
          if (mismatch == 'repository') 'repository': 'example/other',
        }),
      );
      final original = state.readAsStringSync();
      try {
        await autoCommand(
          [state.path, config.path],
          ask: (_, _) => throw Exception('Unexpected model request'),
          call: (tool, args, {input}) async {
            if (tool != 'git' || args.first != 'rev-parse')
              throw Exception('Unexpected command');
            return CheckResult(
              0,
              args.last == 'HEAD'
                  ? (mismatch == 'commit' ? 'c' * 40 : plan['commit'])
                  : '',
            );
          },
        );
        throw Exception('Stale plan accepted');
      } on StateError catch (e) {
        if (!e.message.contains('PRP target changed') ||
            state.readAsStringSync() != original)
          rethrow;
      }
    }
    print('PRP replay and stale target checks passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
