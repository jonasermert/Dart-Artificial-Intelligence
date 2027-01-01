import 'dart:convert';
import 'dart:io';

import '../delivery/autonomous.dart';
import 'code_rag.dart';
import 'rag_models.dart';

/// Only trusted host settings can enable binaries and network destinations.
Future<CodeIndex> buildCodeIndex(
  Files files,
  String? package,
  String scope, {
  Map<String, String>? settings,
}) async {
  final env = settings ?? Platform.environment;
  final program = env['DAI_RAG_INDEXER'];
  if (program == null) return CodeIndex(files, package: package);
  final cache = env['DAI_RAG_CACHE'];
  if (!File(program).isAbsolute ||
      cache == null ||
      !Directory(cache).isAbsolute)
    throw FormatException(
      'Set absolute DAI_RAG_INDEXER and DAI_RAG_CACHE paths',
    );
  final endpoint = env['DAI_RERANK_URL'];
  final models = RagModels(
    modelOrigin(env['DAI_OLLAMA_URL'] ?? 'http://127.0.0.1:11434'),
    env['DAI_EMBED_MODEL'] ?? 'embeddinggemma',
    endpoint == null ? null : modelOrigin(endpoint),
  );
  final process = await Process.start(
    program,
    [],
    workingDirectory: File(program).parent.path,
  );
  return readIndex(process, files, package, scope, cache, models);
}

/// Exchange a single pinned snapshot and validate all rows before ranking.
Future<CodeIndex> readIndex(
  Process process,
  Files files,
  String? package,
  String scope,
  String cache,
  RagModels models,
) async {
  Future<void> write() async {
    process.stdin.add(
      utf8.encode(
        jsonEncode({
          'files': files,
          if (package != null) 'package': package,
          'scope': scope,
          'directory': cache,
          'origin': models.origin.toString(),
          'model': models.model,
        }),
      ),
    );
    await process.stdin.close();
  }

  final output = <int>[];
  try {
    await Future.wait<void>([
      process.stdout.forEach((chunk) {
        if (output.length + chunk.length > 32 * 1024 * 1024)
          throw FormatException('Indexer output too large');
        output.addAll(chunk);
      }),
      process.stderr.drain<void>(),
      write(),
      process.exitCode.then((code) {
        if (code != 0)
          throw StateError(
            'Indexing failed (exit $code). Check model, context size and cache.',
          );
      }),
    ], eagerError: true).timeout(const Duration(minutes: 5));
  } finally {
    process.kill();
  }
  final payload = jsonDecode(utf8.decode(output));
  if (payload is! Map || payload['records'] is! Map)
    throw FormatException('Invalid index response');
  final rows = payload['records'] as Map;
  if (rows.length != files.length || !files.keys.every(rows.containsKey))
    throw FormatException('Index path mismatch');
  final vectors = <String, Vector>{};
  final outlines = <String, List<CodeSymbol>>{};
  final directives = <String, List<String>>{};
  for (final p in files.keys) {
    final row = rows[p];
    if (row is! Map ||
        row['uris'] is! List ||
        (row['uris'] as List).any((item) => item is! String))
      throw FormatException('Invalid index directives');
    outlines[p] = CodeSymbol.parse(row['symbols'], files[p]!);
    final vector = unitVector(row['vector']);
    if (vectors.isNotEmpty && vectors.values.first.length != vector.length)
      throw FormatException('Inconsistent index dimensions');
    vectors[p] = vector;
    directives[p] = List<String>.from(row['uris']);
  }
  return CodeIndex(
    files,
    package: package,
    models: models,
    vectors: vectors,
    directives: directives,
    outlines: outlines,
  );
}
