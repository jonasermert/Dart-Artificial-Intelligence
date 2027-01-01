import 'dart:io';

import '../desktop/lib/core/core.dart';

Map<String, File> skills(String root) {
  final base = Directory('$root/.agents/skills');
  if (!base.existsSync()) return {};
  final result = <String, File>{};
  for (final item in base.listSync(followLinks: false)) {
    final name = item.uri.pathSegments.where((x) => x.isNotEmpty).last;
    if (!RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(name)) continue;
    final file = File('${item.path}/SKILL.md');
    if (file.existsSync() &&
        file.resolveSymbolicLinksSync().startsWith('$root/'))
      result[name] = file;
  }
  return result;
}

String readSkill(String root, String name) {
  final file = skills(root)[name];
  if (file == null || file.lengthSync() > 128000)
    throw FormatException('Skill fehlt oder ist größer als 128 KB');
  return file.readAsStringSync();
}

Future<Mcp> dartServer(
  String root, {
  List<String> args = const ['mcp-server'],
  bool Function(String) confirm = approve,
}) async {
  if (!File('$root/pubspec.yaml').existsSync())
    throw FormatException('Projekt mit pubspec.yaml erforderlich');
  if (!confirm('Dart MCP mit Benutzerrechten in $root starten'))
    throw StateError('Abgelehnt');
  final server = Mcp(
    await Process.start('dart', args, workingDirectory: root),
    root: root,
  );
  try {
    await server.init().timeout(const Duration(seconds: 90));
    return server;
  } catch (_) {
    server.close();
    rethrow;
  }
}

Future<void> flutterCommand(List<String> args) async {
  if (args.isEmpty ||
      args.length > 2 ||
      !['tools', 'skills', 'install'].contains(args.first)) {
    print('dai flutter tools|skills|install [ORDNER]');
    return;
  }
  final root = Directory(args.length == 2 ? args[1] : '.')
      .resolveSymbolicLinksSync();
  if (args.first == 'tools') {
    final server = await dartServer(root);
    try {
      for (final name in server.names.values) {
        print(clean(name));
      }
    } finally {
      server.close();
    }
    return;
  }
  if (args.first == 'install') {
    if (!File('$root/pubspec.yaml').existsSync())
      throw FormatException('Projekt fehlt');
    for (final repo in ['flutter/agent-plugins', 'dart-lang/skills']) {
      final params = [
        'skills',
        'add',
        repo,
        '--skill',
        '*',
        '--agent',
        'universal',
        '--yes',
      ];
      if (!approve(
        'npx ${params.join(" ")} in $root ausführen und Skills installieren',
      ))
        continue;
      final p = await Process.start(
        'npx',
        params,
        workingDirectory: root,
        mode: ProcessStartMode.inheritStdio,
      );
      if (await p.exitCode != 0)
        throw StateError('Installation von $repo fehlgeschlagen');
    }
  }
  final names = skills(root).keys.toList()..sort();
  print(
    names.isEmpty ? 'Keine lokalen Skills in .agents/skills' : names.join('\n'),
  );
}
