import 'dart:async' show TimeoutException;
import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/retrieval/code_rag.dart';

import '../../desktop/lib/delivery/delivery_support.dart' show TransientModelError;
import '../../desktop/lib/chat/ollama_chat.dart';
import 'delivery_engine.dart';
import 'delivery_gate.dart';
import '../../desktop/lib/delivery/discovery.dart';
import '../../desktop/lib/delivery/feature_worker.dart';

export 'delivery_engine.dart' hide runDelivery;

Future<Packet> askOllama(String role, Packet input) => workerRequest(
  role,
  input,
  ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']),
);
Future<Packet> workerRequest(String role, Packet input, Uri endpoint) async {
  final prompt = role == 'retrieval'
      ? retrievalPrompt
      : role == 'discovery'
      ? discoveryPrompt
      : instructions[role] ?? featureInstructions[role];
  if (prompt == null) throw const FormatException('Unknown worker role.');
  final fields = switch (role) {
    'discovery' => {for (final field in discoveryFields) field: 'string'},
    'planner' => {'sources': 'string', 'tests': 'string', 'design': 'string'},
    'reviewer' ||
    'feature-reviewer' ||
    'integration' => {'pass': 'boolean', 'reason': 'string'},
    _ => {'content': 'string'},
  };
  final payload = jsonEncode(input);
  if (utf8.encode(payload).length > 65536)
    throw const FormatException('Input exceeds 64 KiB.');
  final env = Platform.environment;
  final model =
      env['DAI_${role.replaceFirst('feature-', '').toUpperCase()}_MODEL'] ??
      env['OLLAMA_MODEL'] ??
      'qwen3:4b';
  try {
    final text = await ollamaChat(
      endpoint,
      model,
      workflowMessages(prompt, fields, {'stdin': payload}),
      <HttpClient>{},
      fields,
    );
    return jsonDecode(validateAnswer(text, fields)) as Packet;
  } catch (error) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is TransientModelError)
      rethrow;
    throw StateError(
      'Workflow stopped at $role. Check the model, response limits and connection.',
    );
  }
}

Future<String> autoCommand(
  List<String> args, {
  Execute call = execute,
  AskWorker ask = askOllama,
  DeliveryEvaluation? evaluation,
}) => runDelivery(args, call: call, ask: ask, evaluation: evaluation);
