import 'dart:convert';
import 'dart:ffi' show DynamicLibrary;
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../desktop/lib/retrieval/rag_models.dart';
import '../lib/persist.dart';
import '../lib/refresh.dart';

List<String> dependencies(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final uris = <String>{};
  for (final d in unit.directives) {
    if (d is UriBasedDirective) {
      final value = d.uri.stringValue;
      if (value != null) uris.add(value);
    }
    if (d is NamespaceDirective) {
      for (final c in d.configurations) {
        final value = c.uri.stringValue;
        if (value != null) uris.add(value);
      }
    }
  }
  return uris.toList();
}

List<Map<String, dynamic>> symbols(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final result = <Map<String, dynamic>>[];
  void visit(AstNode node, String parent) {
    if (result.length >= 512 || node.length == 0) return;
    String label = parent;
    if (node is Declaration) {
      final name = switch (node) {
        MethodDeclaration d => d.name.lexeme,
        FunctionDeclaration d => d.name.lexeme,
        _ =>
          RegExp(r'\b(?:class|enum|mixin|extension)\s+(\w+)').firstMatch(
                source.substring(node.offset, node.end).split('{').first,
              )?[1] ??
              node.beginToken.lexeme,
      };
      label = parent.isEmpty ? name : '$parent.$name';
      result.add({'name': label, 'start': node.offset, 'end': node.end});
    }
    for (final child in node.childEntities.whereType<AstNode>()) {
      if (child is! FunctionBody && child is! Expression) visit(child, label);
    }
  }

  for (final node in unit.declarations) {
    visit(node, '');
  }
  return result;
}

String digest(String s) => sha256.convert(utf8.encode(s)).toString();

Future<void> main() async {
  final request = jsonDecode(await stdin.transform(utf8.decoder).join()) as Map;
  final files = (request['files'] as Map).cast<String, String>();
  final models = RagModels(
    modelOrigin(request['origin']),
    request['model'],
    null,
  );
  final scope = digest(
    jsonEncode([request['scope'], models.origin.toString(), models.model, 3]),
  );
  final directory = Directory(request['directory']);
  if (!directory.isAbsolute)
    throw FormatException('Expected absolute cache directory');
  directory.createSync(recursive: true);
  if (Platform.isLinux)
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  final db = sqlite3.open('${directory.path}/$scope.sqlite');
  try {
    db.execute('PRAGMA busy_timeout=5000');
    db.execute(createCache);
    final outlines = {for (final p in files.keys) p: symbols(files[p]!)};
    final snapshot = await refresh(
      unitVector: unitVector,
      outlines: outlines,
      files: files,
      digest: digest,
      embed: models.embed,
      dependencies: dependencies,
      cached: {
        for (final row in db.select('SELECT path,hash,payload FROM embeddings'))
          row['path'] as String: (
            hash: row['hash'] as String,
            payload: row['payload'] as String,
          ),
      },
    );
    persist(
      snapshot.rows,
      execute: db.execute,
      paths: () => db
          .select('SELECT path FROM embeddings')
          .map((row) => row['path'] as String),
    );
    stdout.write(
      jsonEncode({
        'updated': snapshot.updated,
        'records': {
          for (final p in files.keys)
            p: {
              ...snapshot.records[p] as Map<String, dynamic>,
              'symbols': outlines[p],
            },
        },
      }),
    );
  } finally {
    db.dispose();
  }
}
