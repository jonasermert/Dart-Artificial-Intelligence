import 'dart:convert';
import 'dart:io';

import '../desktop/lib/core/core.dart';

const sessionHelp = '''dai sessions list [--json]
dai sessions show NAME [--limit 1..200] [--json]
dai sessions fork SOURCE NEW_NAME [--json]
dai sessions export NAME PARENT_FOLDER [--json]
dai sessions restore BACKUP_FOLDER NEW_NAME [--apply] [--json]''';

int parseTurns(String value) {
  if (!RegExp(r'^[0-8]$').hasMatch(value))
    throw FormatException('Choose 0 to 8 previous turns.');
  return int.parse(value);
}

String previewContext(Agent agent) => agent.contextMessages.isEmpty
    ? 'No previous messages.'
    : agent.contextMessages
          .map((r) => clean("${r['role']}> ${r['content']}"))
          .join('\n');

String sessionCommand(String home, List<String> args) {
  if (args.isEmpty || (args.length == 1 && args.first == '--help'))
    return sessionHelp;
  final json = args.last == '--json';
  final command = json ? args.sublist(0, args.length - 1) : args;
  switch (command) {
    case ['fork', final source, final destination]:
      final count = Session(source, home).forkTo(destination);
      if (json) return jsonEncode({'name': destination, 'messages': count});
      return 'Copied $count messages. Continue with dai --session $destination';
    case ['export', final name, final path]:
      final dir = SessionArchive.export(Session(name, home), Directory(path));
      return json
          ? jsonEncode({'folder': dir.path})
          : clean('Plaintext backup saved in ${dir.path}');
    case ['restore', final folder, final name, ...final options]:
      final apply = switch (options) {
        [] => false,
        ['--apply'] => true,
        _ => throw FormatException(sessionHelp),
      };
      final session = Session(name, home);
      final archive = SessionArchive.read(Directory(folder));
      final conflict = session.occupied;
      if (apply) archive.restore(session);
      final status = apply
          ? 'restored'
          : conflict
          ? 'conflict'
          : 'ready';
      return json
          ? jsonEncode({
              'name': name,
              'messages': archive.count,
              'status': status,
            })
          : '$name · ${archive.count} messages · $status';
    case ['list']:
      final rows = Store(home).sessions();
      if (json) return jsonEncode(rows);
      if (rows.isEmpty) return 'No saved sessions.';
      return rows
          .map((r) => clean("${r['name']}  ·  ${r['messages']}"))
          .join('\n');
    case ['show', final name, ...final rest]:
      final limit = switch (rest) {
        [] => 16,
        ['--limit', final n] => int.tryParse(n, radix: 10) ?? 0,
        _ => throw FormatException(sessionHelp),
      };
      final rows = Session(name, home).recent(limit: limit);
      if (rows.isEmpty) throw StateError('Session missing or empty.');
      if (json) return jsonEncode(rows);
      return rows.map((r) => clean("${r['role']}> ${r['content']}")).join('\n');
    default:
      throw FormatException(sessionHelp);
  }
}
