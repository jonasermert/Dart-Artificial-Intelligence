import 'dart:io';

/// Compile outside the two Pub packages so the Dart CLI never attempts
/// dependency resolution. The manifest contains only SDK-only sources.
Future<void> main(List<String> args) async {
  if (args.length != 1 || !File(args.single).isAbsolute)
    throw FormatException('Expected an absolute output path');
  final stage = Directory.systemTemp.createTempSync('dai-sdk-build-');
  try {
    for (final path in [
      'desktop/lib/delivery/autonomous.dart',
      'desktop/lib/retrieval/rag_models.dart',
      'tool/rag_index/bin/sdk_index.dart',
      for (final name in ['persist', 'refresh', 'sdk_graph', 'system_sqlite'])
        'tool/rag_index/lib/$name.dart',
    ]) {
      final target = File('${stage.path}/$path');
      target.parent.createSync(recursive: true);
      File(path).copySync(target.path);
    }
    final result = await Process.run(Platform.resolvedExecutable, [
      'compile',
      'exe',
      'tool/rag_index/bin/sdk_index.dart',
      '-o',
      args.single,
    ], workingDirectory: stage.path);
    stdout.write(result.stdout);
    stderr.write(result.stderr);
    exitCode = result.exitCode;
  } finally {
    stage.deleteSync(recursive: true);
  }
}
