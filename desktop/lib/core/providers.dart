part of 'core.dart';

Future<String> checkOllama(
  Uri origin,
  String model, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  Future<String> probe() async {
    final request = await client.getUrl(origin.resolve('/api/tags'));
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != 200) return 'http_${response.statusCode}';
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 1048576) return 'invalid_response';
      bytes.addAll(chunk);
    }
    final body = jsonDecode(utf8.decode(bytes));
    if (body is! Json || body['models'] is! List) return 'invalid_response';
    final tagged = model.split('/').last.contains(':')
        ? model
        : '$model:latest';
    for (final item in body['models'] as List) {
      if (item is! Json || item['name'] is! String) return 'invalid_response';
      if (item['name'] == model || item['name'] == tagged) return 'ready';
    }
    return 'model_missing';
  }

  try {
    return await probe().timeout(timeout);
  } on TimeoutException {
    return 'timeout';
  } on IOException {
    return 'unreachable';
  } on FormatException {
    return 'invalid_response';
  } finally {
    client.close(force: true);
  }
}

const providers = {
  'openai': ('https://api.openai.com/v1/chat/completions', 'OPENAI_API_KEY'),
  'claude': (
    'https://api.anthropic.com/v1/chat/completions',
    'ANTHROPIC_API_KEY',
  ),
  'gemini': (
    'https://generativelanguage.googleapis.com/v1beta/openai/chat/completions',
    'GEMINI_API_KEY',
  ),
};

extension Transport on Agent {
  Future<Json> sendMessages(List<Json> messages, bool allowTools) async {
    final local = provider == 'ollama';
    final cfg = providers[provider];
    if (!local && cfg == null) throw FormatException('Unbekannter Provider');
    final stream = onToken != null && allowTools;
    final client = HttpClient();
    try {
      final uri = local ? endpoint : Uri.parse(cfg!.$1);
      final req = await client.postUrl(uri);
      req.followRedirects = false;
      if (!local) {
        final key = Platform.environment[cfg!.$2];
        if (key == null) throw StateError('${cfg.$2} fehlt.');
        req.headers.set('Authorization', 'Bearer $key');
      }
      req.headers.contentType = ContentType.json;
      req.write(
        jsonEncode({
          'model': model,
          'stream': stream,
          'messages': messages,
          if (allowTools) 'tools': tools,
          if (provider == 'claude') 'max_tokens': 4096,
        }),
      );
      final res = await req.close();
      if (res.statusCode != 200)
        throw StateError(
          '$provider HTTP ${res.statusCode}. Modell und Zugang prüfen.',
        );
      if (!stream) {
        final data = jsonDecode(await utf8.decoder.bind(res).join());
        final reply =
            (local ? data['message'] : data['choices'][0]['message']) as Json;
        reply.remove('thinking');
        return reply;
      }
      return await collect(
        res.transform(utf8.decoder).transform(const LineSplitter()),
        local,
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<Json> collect(Stream<String> lines, bool local) async {
    final text = StringBuffer();
    final calls = <int, Json>{};
    bool done = false;
    await for (var line in lines) {
      if (line.isEmpty) continue;
      if (!local) {
        if (!line.startsWith('data:')) continue;
        line = line.substring(5).trim();
        if (line == '[DONE]') {
          done = true;
          break;
        }
      }
      final data = jsonDecode(line);
      if (data['error'] != null) throw StateError('Provider meldet Fehler');
      if (!local && data['choices'].isEmpty) continue;
      final msg = local ? data['message'] : data['choices'][0]['delta'];
      final token = msg?['content'] ?? '';
      if (token != '') {
        text.write(token);
        onToken?.call(token);
      }
      for (final c in msg?['tool_calls'] ?? []) {
        if (local) {
          calls[calls.length] = c;
          continue;
        }
        final entry = calls.putIfAbsent(
          c['index'] ?? 0,
          () => {
            'type': 'function',
            'function': {'name': '', 'arguments': ''},
          },
        );
        if (c['id'] != null) entry['id'] = c['id'];
        if (c['extra_content'] != null)
          entry['extra_content'] = c['extra_content'];
        for (final k in ['name', 'arguments']) {
          entry['function'][k] += c['function']?[k] ?? '';
        }
      }
      if (local && data['done'] == true) {
        done = true;
        break;
      }
    }
    if (!done) throw StateError('Stream abgebrochen');
    return {
      'role': 'assistant',
      'content': text.toString(),
      if (calls.isNotEmpty) 'tool_calls': calls.values.toList(),
    };
  }
}
