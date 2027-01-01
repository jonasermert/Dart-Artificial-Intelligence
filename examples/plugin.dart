import 'dart:convert';
import 'dart:io';

/// Eigenes Dart-Werkzeug als MCP-Server. Ersetze Name, Beschreibung und run.
String run(String input) =>
    '${input.split(RegExp(r"\s+")).where((w) => w.isNotEmpty).length} Wörter';
Future<void> main() async {
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final req = jsonDecode(line);
    if (req['id'] == null) continue;
    final result = switch (req['method']) {
      'initialize' => {
        'protocolVersion': '2025-06-18',
        'serverInfo': {'name': 'words', 'version': '1.0'},
        'capabilities': {'tools': {}},
      },
      'tools/list' => {
        'tools': [
          {
            'name': 'count_words',
            'description': 'Zählt Wörter',
            'inputSchema': {
              'type': 'object',
              'properties': {
                'text': {'type': 'string'},
              },
              'required': ['text'],
            },
          },
        ],
      },
      'tools/call' => {
        'content': [
          {'type': 'text', 'text': run(req['params']['arguments']['text'])},
        ],
      },
      _ => {},
    };
    stdout.writeln(
      jsonEncode({'jsonrpc': '2.0', 'id': req['id'], 'result': result}),
    );
  }
}
