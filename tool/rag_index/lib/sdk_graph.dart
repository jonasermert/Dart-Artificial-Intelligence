import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<Map<String, List<String>>> sdkGraph(
  Map<String, String> files, {
  required RegExp dartPath,
  String? package,
  Map<String, List<Map<String, dynamic>>>? outlines,
  String sdk = 'dart',
}) async {
  if (files.keys.any((p) => !dartPath.hasMatch(p) || p.length > 200) ||
      files.keys.map((p) => p.toLowerCase()).toSet().length != files.length)
    throw FormatException('Invalid snapshot paths');
  if (package != null && !RegExp(r'^[a-zA-Z0-9_]+$').hasMatch(package))
    throw FormatException('Invalid package');
  final edges = <String, List<String>>{};
  final temp = Directory.systemTemp.createTempSync('dai-analysis-');
  Process? server;
  try {
    final root = temp.resolveSymbolicLinksSync();
    for (final e in files.entries) {
      final file = File('$root/${e.key}');
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(e.value);
    }
    final config = File('$root/.dart_tool/package_config.json')
      ..createSync(recursive: true);
    config.writeAsStringSync(
      jsonEncode({
        'configVersion': 2,
        'packages': [
          if (package != null)
            {'name': package, 'rootUri': '../', 'packageUri': 'lib/'},
        ],
      }),
    );
    final process = server = await Process.start(sdk, [
      'language-server',
      '--protocol=analyzer',
    ], workingDirectory: root);
    unawaited(process.stderr.drain<void>());
    final lines = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    int count = 0;
    void collect(dynamic event) {
      if (event['event'] != 'analysis.outline' || outlines == null) return;
      final data = event['params'];
      final file = data['file'] as String;
      if (!file.startsWith('$root/')) return;
      final path = file.substring(root.length + 1);
      if (!files.containsKey(path)) return;
      final rows = <Map<String, dynamic>>[];
      void visit(dynamic node, String parent) {
        final name = node['element']['name'] as String;
        final label = parent.isEmpty ? name : '$parent.$name';
        final start = node['offset'] as int;
        final end = start + (node['length'] as int);
        if (rows.length >= 512 || end <= start) return;
        rows.add({'name': label, 'start': start, 'end': end});
        for (final child in node['children'] ?? []) {
          visit(child, label);
        }
      }

      for (final child in data['outline']['children'] ?? []) {
        visit(child, '');
      }
      outlines[path] = rows;
    }

    Future<dynamic> request(String method, Map<String, Object> params) async {
      final id = (++count).toString();
      process.stdin.writeln(
        jsonEncode({'id': id, 'method': method, 'params': params}),
      );
      while (await lines.moveNext()) {
        final message = jsonDecode(lines.current);
        collect(message);
        if (message['id'] != id) continue;
        if (message['error'] != null)
          throw StateError('$method: ${message['error']}');
        return message['result'];
      }
      throw StateError('Analysis server closed');
    }

    await request('analysis.setAnalysisRoots', {
      'included': [root],
      'excluded': <String>[],
    }).timeout(const Duration(seconds: 30));

    if (outlines != null && files.isNotEmpty) {
      await request('analysis.setSubscriptions', {
        'subscriptions': {
          'OUTLINE': [for (final path in files.keys) '$root/$path'],
        },
      }).timeout(const Duration(seconds: 30));
    }
    for (final path in files.keys) {
      final nav = await request('analysis.getNavigation', {
        'file': '$root/$path',
        'offset': 0,
        'length': files[path]!.length,
      }).timeout(const Duration(seconds: 30));
      final paths = (nav['files'] as List).cast<String>();
      final imports = <String>{};
      for (final target in nav['targets']) {
        if (!['LIBRARY', 'COMPILATION_UNIT'].contains(target['kind'])) continue;
        final file = paths[target['fileIndex'] as int];

        if (!file.startsWith('$root/')) continue;
        final relative = file.substring(root.length + 1);
        if (relative == path || !files.containsKey(relative)) continue;
        imports.add('../' * ('/'.allMatches(path).length) + relative);
      }
      edges[path] = imports.toList();
    }
    if (outlines != null) {
      Future<void> finish() async {
        while (outlines.length < files.length && await lines.moveNext()) {
          collect(jsonDecode(lines.current));
        }
      }

      await finish().timeout(const Duration(seconds: 15));
      if (outlines.length != files.length)
        throw StateError('Incomplete analyzer outline');
    }
    await request('server.shutdown', {}).timeout(const Duration(seconds: 5));
    await lines.cancel();
    await process.exitCode.timeout(const Duration(seconds: 5));
    return edges;
  } finally {
    server?.kill();
    temp.deleteSync(recursive: true);
  }
}
