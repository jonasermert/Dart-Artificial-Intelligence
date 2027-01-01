import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/retrieval/code_rag.dart';
import '../../desktop/lib/chat/ollama_chat.dart';
import '../../desktop/lib/retrieval/rag_models.dart';
import '../retrieval/rag_chat_retry.dart';

Future<String> _chat(
  Uri origin,
  String model,
  List<Map<String, dynamic>> messages,
) => retryRetrievalChat(
  () => ollamaChat(origin, model, messages, <HttpClient>{}, {
    'content': 'string',
  }),
);

/// Fixed public examples only. Never read project files or log model output.
Future<void> probe(String service, Map<String, String> env) async {
  final origin = modelOrigin(
    service == 'reranker'
        ? env['DAI_RERANK_URL'] ?? (throw FormatException('Missing endpoint'))
        : env['DAI_OLLAMA_URL'] ?? 'http://127.0.0.1:11434',
  );
  final client = RagModels(
    origin,
    env['DAI_EMBED_MODEL'] ?? 'embeddinggemma',
    origin,
  );
  switch (service) {
    case 'embeddings':
      await client.embed(['reset password', 'list orders']);
    case 'reranker':
      await client.rerank('reset password', {
        'a': 'list orders',
        'b': 'change account password',
      });
    case 'pipeline':
      final models = RagModels(
        origin,
        client.model,
        modelOrigin(
          env['DAI_RERANK_URL'] ?? (throw FormatException('Missing endpoint')),
        ),
      );
      const files = {
        'account.dart':
            "import 'token.dart';\nvoid resetPassword() => issueToken();",
        'token.dart': 'void issueToken() {}',
      };
      final vectors = await models.embed([
        for (final e in files.entries) '${e.key}\n${e.value}',
      ]);
      final index = CodeIndex(
        files,
        models: models,
        vectors: {for (final (i, p) in files.keys.indexed) p: vectors[i]},
      );
      final hits = await index.retrieve(
        {'title': 'reset password', 'acceptance': 'issue token'},
        (role, input) async {
          final result = await _chat(
            origin,
            env['DAI_RETRIEVAL_MODEL'] ?? env['OLLAMA_MODEL'] ?? 'qwen3:4b',
            [
              {'role': 'system', 'content': retrievalPrompt},
              {'role': 'user', 'content': jsonEncode(input)},
            ],
          );
          final obj = jsonDecode(result);
          if (obj is! Map<String, dynamic> ||
              obj.length != 1 ||
              obj['content'] is! String ||
              (obj['content'] as String).length > 200)
            throw FormatException('Invalid follow-up');
          return obj;
        },
      );
      if (hits.length != 2 || hits.any((e) => !files.containsKey(e['path'])))
        throw StateError('Missing model evidence');
    case 'chat':
      final text = await _chat(
        origin,
        env['DAI_RETRIEVAL_MODEL'] ?? env['OLLAMA_MODEL'] ?? 'qwen3:4b',
        [
          {
            'role': 'user',
            'content': 'Return a JSON object with one string field named content containing a short search query for password reset.',
          },
        ],
      );
      final object = jsonDecode(text);
      if (object is! Map ||
          object.length != 1 ||
          object['content'] is! String ||
          (object['content'] as String).trim().isEmpty)
        throw FormatException('Unexpected chat output');
    default:
      throw ArgumentError('Unknown service');
  }
}

Future<void> main(List<String> args) async {
  try {
    await probe(args.single, Platform.environment);
  } on SocketException {
    exitCode = 10;
  } on TimeoutException {
    exitCode = 11;
  } on HandshakeException {
    exitCode = 12;
  } on HttpException {
    exitCode = 13;
  } on StateError catch (e) {
    exitCode = e.message == 'HTTP error' ? 13 : 14;
  } on FormatException {
    exitCode = 14;
  } on TypeError {
    exitCode = 14;
  }
}
