import '../../desktop/lib/delivery/autonomous.dart' show dartPath;
import '../../desktop/lib/retrieval/code_rag.dart';
import '../../tool/rag_index/lib/sdk_graph.dart';

const graphFixture = {
  'entry.dart': """/*
import 'ignored.dart';
*/
import 'fallback.dart' if (dart.library.io) 'native.dart';
export 'public.dart';
part 'piece.dart';
""",
  'fallback.dart': 'const fallback=1;',
  'native.dart': 'const nativeValue=2;',
  'public.dart': 'const publicValue=3;',
  'piece.dart': "part of 'entry.dart';",
  'ignored.dart': 'const unrelated=4;',
};
const expected = {'fallback.dart', 'native.dart', 'public.dart', 'piece.dart'};

void checkGraph(CodeIndex index) {
  final hits = index.search(
    ['unseen'],
    semantic: {
      'unseen': [0, 1],
    },
  );
  if (hits.length != 5 ||
      hits.first != 'entry.dart' ||
      !hits.toSet().containsAll(expected)) {
    throw StateError(
      'Expected the entry and exactly its four dependencies, got $hits',
    );
  }
}

Future<void> main() async {
  const files = graphFixture;

  final edges = await sdkGraph(files, dartPath: dartPath);
  checkGraph(
    CodeIndex(
      files,
      directives: edges,
      vectors: {
        for (final p in files.keys) p: p == 'entry.dart' ? [0, 1] : [1, 0],
      },
    ),
  );
  print('SDK Analyzer graph checks passed.');
}
