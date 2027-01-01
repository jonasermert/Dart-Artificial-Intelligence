import 'dart:convert';
import 'dart:io';

// Collect dependency licenses from the exact package resolution used to build.
void main(List<String> args) {
  final rag = args.length == 2 && args.last == '--rag';
  final dir = Directory(rag ? args.first : args.single)
    ..createSync(recursive: true);
  for (final name in ['LICENSE', 'NOTICE', 'docs/legal/THIRD_PARTY_LICENSES.md']) {
    File(name).copySync('${dir.path}/${File(name).uri.pathSegments.last}');
  }
  final sdk = File(Platform.resolvedExecutable).parent.parent;
  File('${sdk.path}/LICENSE').copySync('${dir.path}/dart.txt');
  final config = File(
    rag
        ? 'tool/rag_index/.dart_tool/package_config.json'
        : '.dart_tool/package_config.json',
  );
  for (final p in jsonDecode(config.readAsStringSync())['packages']) {
    if (p['name'] == (rag ? 'dai_rag_index' : 'dai_cli')) continue;
    final path = Directory.fromUri(config.absolute.uri.resolve(p['rootUri']))
        .uri
        .resolve('LICENSE');
    File.fromUri(path).copySync('${dir.path}/${p['name']}.txt');
    final notice = File.fromUri(path.resolve('NOTICE'));
    if (notice.existsSync()) notice.copySync('${dir.path}/${p["name"]}.NOTICE');
  }
}
