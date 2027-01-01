import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/delivery/discovery.dart';

void check(bool value) {
  if (!value) throw Exception('Discovery invariant failed');
}

Future<void> main() async {
  final tree = Inventory(
    [
      for (final p in [
        'lib/cart.dart',
        'lib/a.dart',
        'lib/old.dart',
        'test/cart_test.dart',
        'other/file.dart',
        'pubspec.yaml',
      ])
        '100644 blob x\t$p',
      '120000 blob x\tlib/link.dart',
      '120000 blob x\tlib/link',
    ].join('\x00'),
  );
  final issue = {'title': 'cart'};
  check(
    tree.rank(issue).first == 'lib/cart.dart' && tree.rank(issue).length == 4,
  );
  final base = {
    'discover': true,
    'command': ['dart', 'test'],
    'allowDelete': true,
    'allowRename': true,
    'pub': 'dart',
  };
  Future<Selection> run(Packet changes, [Packet? options]) => discover(
    tree,
    issue,
    options ?? base,
    (_, input) async => {
      for (final k in discoveryFields) k: '',
      'sources': 'lib/cart.dart',
      'tests': 'test/cart_test.dart',
      ...changes,
    },
    manifest: 'name: demo',
  );
  final ok = await run({
    'delete': 'lib/a.dart',
    'rename': 'lib/old.dart->lib/new.dart',
    'addPackages': 'dev:test@^1.2.3',
    'removePackages': 'unused',
  });
  check(
    ok.ops.removed.length == 2 && ok.ops.moves.values.single == 'lib/new.dart',
  );
  check(
    (await run({'sources': '', 'delete': 'lib/a.dart'})).scope.sources.isEmpty,
  );
  check(
    (await run({'sources': 'lib/new.dart'})).scope.create
        .contains('lib/new.dart'),
  );
  Future<void> invalid(Packet fields, [Packet? options]) async {
    try {
      await run(fields, options);
    } on FormatException {
      return;
    }
    throw Exception('Unexpected acceptance of $fields');
  }

  for (final bad in [
    {'delete': 'lib/cart.dart'},
    {'delete': 'test/cart_test.dart'},
    {'rename': 'lib/old.dart->lib/a.dart'},
    {'rename': 'lib/a.dart->lib/link/c.dart'},
    {'rename': 'lib/old.dart->lib/OLD.dart'},
    {'delete': 'other/file.dart'},
    {'sources': 'lib/link.dart'},
    {'sources': '../outside.dart'},
    {'sources': 'lib/new.dart', 'rename': 'lib/a.dart->lib/new.dart'},
    {'addPackages': 'pkg@{git: url}'},
    {'addPackages': 'dev:test@^1.2.3', 'removePackages': 'test'},
    {'removePackages': '--offline'},
    {'sources': ''},
    {'tests': 'lib/cart.dart'},
  ]) {
    await invalid(bad);
  }
  await invalid({'delete': 'lib/a.dart'}, {...base, 'allowDelete': false});
  await invalid(
    {'rename': 'lib/old.dart->lib/v2.dart'},
    {...base, 'allowRename': false},
  );
  await invalid({'addPackages': 'test@1.2.3'}, {...base}..remove('pub'));
  print('Discovery checks passed.');
}
