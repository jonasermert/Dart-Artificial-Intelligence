import '../../desktop/lib/delivery/autonomous.dart' show dartPath;
import '../../desktop/lib/retrieval/rag_models.dart' show unitVector;
import '../../tool/retrieval/compare_retrieval.dart' show withinTolerance;
import '../../desktop/lib/retrieval/code_rag.dart';
import '../../tool/rag_index/lib/sdk_graph.dart';
import '../../tool/rag_index/lib/refresh.dart';

void check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> main() async {
  check(
    withinTolerance(.95 - 1) &&
        !withinTolerance(.94999 - 1) &&
        !withinTolerance(double.nan),
    'Regression boundary',
  );
  final outlines = <String, List<Map<String, dynamic>>>{};
  final files = {
    'a.dart':
        'class Foo {\n  void logout(){ /*${'x' * 120}*/ }\n  void renewSession(){}\n}',
    'b.dart': 'void login(){}',
  };
  await sdkGraph(files, dartPath: dartPath, outlines: outlines);
  final index = CodeIndex(
    files,
    outlines: {
      for (final p in files.keys) p: CodeSymbol.parse(outlines[p], files[p]!),
    },
  );
  final chunks = <String>[];
  await refresh(
    unitVector: unitVector,
    files: files,
    cached: {},
    digest: (s) => s,
    dependencies: (_) => [],
    outlines: outlines,
    embed: (inputs) async {
      chunks.addAll(inputs);
      return [
        for (final _ in inputs) [1.0],
      ];
    },
  );
  check(
    chunks.any((s) => s.startsWith('a.dart\nvoid renewSession')),
    'AST boundary',
  );
  final trace = RetrievalTrace();
  final result = await index.retrieve(
    {'title': 'login and logout'},
    (role, input) async {
      check(input['assessment'] is Map, 'Missing assessment');
      return {
        'content': trace.assessments == 0
            ? '{"reject":["b.dart"],"query":"renewSession"}'
            : '{"reject":[],"query":""}',
      };
    },
    adaptive: true,
    trace: trace,
  );
  check(
    trace.corrections == 1 && trace.rejected == 1 && trace.queries.length == 4,
    'Missing correction',
  );
  check(
    result.single['symbol'] == 'Foo.renewSession' &&
        result.single['line'] == 3 &&
        !result.single['text'].contains('logout'),
    'Wrong symbol $result',
  );
  final invalid = RetrievalTrace();
  final safe = await index.retrieve(
    {'title': 'login'},
    (_, _) async => {'content': '{"reject":["unknown"],"query":"danger"}'},
    adaptive: true,
    trace: invalid,
  );
  check(
    invalid.stop == 'invalid' && safe.first['path'] == 'b.dart',
    'Unknown path',
  );
  try {
    CodeSymbol.parse([
      {'name': 'bad', 'start': -1, 'end': 10},
    ], '');
    throw StateError('Bad offset');
  } on FormatException {
    /* expected */
  }
  print(
    'Outline, hierarchy, decomposition, self-assessment and correction passed.',
  );
}
