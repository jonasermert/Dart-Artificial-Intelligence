import 'dart:io';

import '../../desktop/lib/retrieval/code_rag.dart';
import '../../desktop/lib/delivery/discovery.dart';

void check(bool value, String reason) {
  if (!value) throw StateError(reason);
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('rag-');
  String git(List<String> args) {
    final r = Process.runSync('git', args, workingDirectory: dir.path);
    if (r.exitCode != 0) throw StateError(r.stderr);
    return r.stdout;
  }

  try {
    git(['init', '-q']);
    for (final e in {
      'lib/account.dart': "export 'src/data.dart';",
      'lib/src/data.dart': 'int renewSession()=>1;',
      'test/account_test.dart': "import 'package:demo/account.dart';",
      'lib/noise.dart': 'void other(){}',
      'lib/huge.dart': 'x' * 18001,
      'private/key.dart': 'renewSession',
      'pubspec.yaml': 'name: demo',
    }.entries) {
      File('${dir.path}/${e.key}')
        ..createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    Link('${dir.path}/lib/link.dart').createSync('noise.dart');
    git(['add', '.']);
    git([
      '-c',
      'user.name=Fixture',
      '-c',
      'user.email=test@example.invalid',
      '-c',
      'commit.gpgsign=false',
      'commit',
      '-qm',
      'base',
    ]);
    final sha = git(['rev-parse', 'HEAD']).trim();
    final tree = Inventory(git(['ls-tree', '-rlz', sha]));
    File('${dir.path}/lib/src/data.dart').writeAsStringSync('dirty');
    int requests = 0;
    await discover(
      tree,
      {'title': 'authentication', 'acceptance': 'rotate credentials'},
      {
        'discover': true,
        'rag': true,
        'command': ['dart', 'test'],
      },
      (role, input) async {
        final hits = input['evidence'] as List;
        if (role == 'retrieval') {
          requests++;
          if (requests == 1) check(hits.isEmpty, 'unexpected initial match');
          return {'content': 'renewSession'};
        }
        check(role == 'discovery' && requests == 2, 'bounded follow-up');
        check(
          hits.first['text'] == 'int renewSession()=>1;',
          'unpinned source',
        );
        check(
          hits.last['path'] == 'test/account_test.dart' && hits.length == 3,
          'two-hop graph',
        );
        check(input['inventory'].first == 'lib/src/data.dart', 'ranking');
        return {
          for (final f in discoveryFields) f: '',
          'sources': 'lib/src/data.dart',
          'tests': 'test/account_test.dart',
        };
      },
      readPinned: (path) async {
        check(!path.contains(RegExp('link|huge|private')), 'ineligible read');
        return git(['show', '$sha:$path']);
      },
    );
    // Keep utilities that merely share incoming edges below a real adapter.
    List<String> rankBridge({bool graph = true, bool reverse = false}) {
      final code = CodeIndex(
        {
          'caller.dart': '',
          'target.dart': '',
          'utility.dart': '',
          'adapter.dart': '',
        },
        directives: {
          'caller.dart': ['adapter.dart', 'utility.dart'],
          'target.dart': ['utility.dart', if (reverse) 'adapter.dart'],
          'adapter.dart': [if (!reverse) 'target.dart'],
          'utility.dart': [],
        },
        vectors: {
          'caller.dart': [1.0, 0.0],
          'target.dart': [.99, .141],
          'utility.dart': [.9, .436],
          'adapter.dart': [.89, .456],
        },
      );
      return code.search(
        ['opaque'],
        graph: graph,
        semantic: {
          'opaque': [1, 0],
        },
      );
    }

    check(rankBridge()[2] == 'adapter.dart', 'Missed directed bridge');
    check(
      rankBridge(graph: false)[2] == 'utility.dart',
      'Changed graph-free order',
    );
    check(
      rankBridge(reverse: true)[2] == 'utility.dart',
      'Boosted common dependency',
    );
    final index = CodeIndex({
      'a.dart': 'token login',
      'b.dart': 'login',
      'c.dart': 'billing',
    });
    check(
      index.search(['token']).join(',') == 'a.dart,b.dart',
      'local vector recall',
    );
    var calls = 0;
    await index.retrieve({
      'title': 'token',
    }, (_, _) async => {'content': 'query${++calls}'});
    check(calls == 2, 'unbounded requests');
    final evaluation = await Process.run(Platform.resolvedExecutable, [
      File.fromUri(Platform.script.resolve('../../tool/retrieval/evaluate_code_rag.dart')).path,
      File.fromUri(Platform.script.resolve('../../examples/rag/golden.json')).path,
    ]);
    check(
      evaluation.exitCode == 0,
      'Golden evaluation failed: ${evaluation.stderr} ${evaluation.stdout}',
    );
    print('Code retrieval checks passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
