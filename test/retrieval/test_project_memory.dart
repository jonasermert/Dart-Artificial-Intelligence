import 'dart:io';

import '../../desktop/lib/retrieval/project_memory.dart';
import '../../desktop/lib/delivery/discovery.dart';

void check(bool v) {
  if (!v) throw StateError('Memory invariant failed');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('dai-history-');
  try {
    ProjectMemory open([int day = 1, String repo = 'org/project']) =>
        ProjectMemory.open(
          repo,
          directory: dir.path,
          clock: DateTime.utc(2027, 1, day),
        )!;
    final issue = {
      'id': 'reset',
      'title': 'Token rotation',
      'acceptance': 'Invalidate old token',
    };
    open().remember(issue, 'a' * 40, [
      'lib/auth.dart',
      'private.dart',
      '../x.dart',
      'pubspec.yaml',
    ], 2);
    check(
      open(2).search('token').length == 1 &&
          open(2, 'org/other').read().isEmpty &&
          open(92).read().isEmpty,
    );
    check(open(2).recall(issue).length == 2);
    final tree = Inventory(
      '100644 blob ${'a' * 40}\tlib/auth.dart\x00100644 blob ${'b' * 40}\ttest/auth_test.dart\x00',
    );
    await discover(
      tree,
      issue,
      {
        'discover': true,
        'command': ['dart', 'test'],
      },
      (role, input) async {
        check(
          input['previouslyChanged'].single == 'lib/auth.dart' &&
              input['inventory'].first == 'lib/auth.dart',
        );
        return {
          for (final f in discoveryFields) f: '',
          'sources': 'lib/auth.dart',
          'tests': 'test/auth_test.dart',
        };
      },
      preferred: open().recall(issue),
    );
    open(2).remember(issue, 'b' * 40, ['lib/new.dart'], 1);
    check(open(3).recall(issue).single == 'lib/new.dart');
    open(3).save('reset');
    check(open(4).read().isEmpty);
    print(
      'Persistent memory, isolation, expiry, inventory and deletion passed.',
    );
  } finally {
    dir.deleteSync(recursive: true);
  }
}
