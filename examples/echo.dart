import 'dart:convert';
import 'dart:io';

Future<void> main() async {
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    final req = jsonDecode(line);
    if (req['id'] == null) continue;
    final result = switch (req['method']) {
      'initialize' => {
        'protocolVersion': '2025-06-18',
        'serverInfo': {'name': 'echo', 'version': '1.0'},
        'capabilities': {'tools': {}},
      },
      'tools/list' => {
        'tools': [
          {
            'name': 'echo',
            'description': 'Wiederhole den Text',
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
          {'type': 'text', 'text': req['params']['arguments']['text']},
        ],
      },
      _ => {},
    };
    stdout.writeln(
      jsonEncode({'jsonrpc': '2.0', 'id': req['id'], 'result': result}),
    );
  }
}
