import 'dart:convert';
import 'dart:io';
import '../../../desktop/lib/delivery/autonomous.dart' show dartPath;

import '../../../desktop/lib/retrieval/rag_models.dart';
import '../lib/persist.dart';
import '../lib/refresh.dart';
import '../lib/sdk_graph.dart';
import '../lib/system_sqlite.dart';

/// Hash all unique inputs in one process. No content or repository-controlled
/// filenames are passed in command arguments.
Future<Map<String, String>> fingerprints(Iterable<String> values) async {
  final dir = Directory.systemTemp.createTempSync('dai-hashes-');
  try {
    final inputs = values.toSet().toList();
    for (final (i, value) in inputs.indexed) {
      File('${dir.path}/$i').writeAsStringSync(value);
    }
    final result = await Process.run(
      Platform.isMacOS ? '/usr/bin/shasum' : '/usr/bin/sha256sum',
      [
        if (Platform.isMacOS) ...['-a', '256'],
        for (final i in inputs.asMap().keys) '$i',
      ],
      workingDirectory: dir.path,
    );
    if (result.exitCode != 0) throw StateError('Cannot fingerprint snapshot');
    final lines = LineSplitter.split(result.stdout).toList();
    if (lines.length != inputs.length)
      throw StateError('Incomplete fingerprints');
    final hashes = <String, String>{};
    for (final (i, line) in lines.indexed) {
      final match = RegExp(r'^([0-9a-f]{64})\s+([0-9]+)$').firstMatch(line);
      if (match == null || match[2] != '$i')
        throw FormatException('Invalid fingerprint');
      hashes[inputs[i]] = match[1]!;
    }
    return hashes;
  } finally {
    dir.deleteSync(recursive: true);
  }
}

Future<void> main() async {
  final request = jsonDecode(await stdin.transform(utf8.decoder).join()) as Map;
  final files = (request['files'] as Map).cast<String, String>();
  final directory = Directory(request['directory']);
  if (!directory.isAbsolute ||
      files.length > 128 ||
      files.values.any((s) => utf8.encode(s).length > 65536))
    throw FormatException('Invalid SDK snapshot');
  final models = RagModels(
    modelOrigin(request['origin']),
    request['model'],
    null,
  );
  final scope = jsonEncode([
    'sdk-v3',
    request['scope'],
    models.origin.toString(),
    models.model,
  ]);
  final hashes = await fingerprints([scope, ...files.values]);
  final outlines = <String, List<Map<String, dynamic>>>{};
  final edges = await sdkGraph(
    dartPath: dartPath,
    files,
    package: request['package'],
    outlines: outlines,
  );
  directory.createSync(recursive: true);
  await withDatabase('${directory.path}/${hashes[scope]}.sqlite', (db) async {
    run(db, 'PRAGMA busy_timeout=5000');
    run(db, createCache);
    Map<String, String> keys() => run(db, 'SELECT path,hash FROM embeddings');
    final cached = <String, CachedFile>{};
    run(db, 'BEGIN');
    try {
      final payloads = run(db, 'SELECT path,payload FROM embeddings');
      for (final e in keys().entries) {
        cached[e.key] = (hash: e.value, payload: payloads[e.key]!);
      }
    } finally {
      run(db, 'COMMIT');
    }
    // Resolved dependencies can change when a different file is added or
    // deleted. Only embeddings are reusable by content hash.
    final snapshot = await refresh(
      unitVector: unitVector,
      outlines: outlines,
      files: files,
      cached: cached,
      digest: (text) => hashes[text]!,
      dependencies: (_) => [],
      embed: models.embed,
    );
    persist(
      snapshot.rows,
      execute: (sql, args) => run(db, sql, args),
      paths: () => keys().keys,
    );
    stdout.write(
      jsonEncode({
        'updated': snapshot.updated,
        'records': {
          for (final p in files.keys)
            p: {
              'vector': snapshot.records[p]['vector'],
              'uris': edges[p],
              'symbols': outlines[p],
            },
        },
      }),
    );
  });
}
