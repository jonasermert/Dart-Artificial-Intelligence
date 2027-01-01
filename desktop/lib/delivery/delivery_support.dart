import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'autonomous.dart';
import '../retrieval/rag_models.dart' show modelOrigin;

int deliveryLimit(String key, int fallback, int low, int high) {
  final raw = Platform.environment[key];
  if (raw == null) return fallback;
  final value = int.tryParse(raw);
  if (value == null || value < low || value > high) {
    throw FormatException('$key must be between $low and $high');
  }
  return value;
}

Map<String, int> deliveryLimits() => {
  'calls': deliveryLimit('DAI_MAX_CALLS', 64, 1, 256),
  'retries': deliveryLimit('DAI_RETRIES', 2, 0, 4),
  'memoryMiB': deliveryLimit('DAI_MEMORY_MIB', 1024, 256, 8192),
  'cpus': deliveryLimit('DAI_CPUS', 2, 1, 8),
  'seconds': deliveryLimit('DAI_DOCKER_SECONDS', 180, 10, 900),
};

/// Probe the TEI health endpoint without sending queries or repository data.
Future<String> rerankerHealth(
  String endpoint, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final client = HttpClient();
  Future<String> probe() async {
    final origin = modelOrigin(endpoint);
    if (origin.port < 1 || origin.port > 65535) return 'invalid';
    final request = await client.getUrl(origin.resolve('/health'));
    request.followRedirects = false;
    final response = await request.close();
    return response.statusCode == 200 ? 'ready' : 'unavailable';
  }

  try {
    return await probe().timeout(timeout);
  } on FormatException {
    return 'invalid';
  } on ArgumentError {
    return 'invalid';
  } on TimeoutException {
    return 'timeout';
  } on IOException {
    return 'unavailable';
  } finally {
    client.close(force: true);
  }
}

Future<String> indexerStatus(String path) async {
  if (!File(path).isAbsolute || !File(path).existsSync()) return 'missing';
  // Test effective execute permission without running the configured binary.
  try {
    final result = await Process.run('/bin/test', ['-x', path]);
    return result.exitCode == 0 ? 'ready' : 'not executable';
  } on ProcessException {
    return 'unavailable';
  }
}

Future<Packet> deliveryDoctor(Uri origin, String model) async {
  final checks = <String, String>{};
  Future<void> check(String key, String exe, List<String> args) async {
    try {
      final child = await Process.start(exe, args);
      final timer = Timer(
        const Duration(seconds: 8),
        () => child.kill(ProcessSignal.sigkill),
      );
      try {
        await Future.wait([
          child.stdout.drain<void>(),
          child.stderr.drain<void>(),
        ]);
        checks[key] = await child.exitCode == 0 ? 'ready' : 'failed';
      } finally {
        timer.cancel();
      }
    } on ProcessException {
      checks[key] = 'missing';
    }
  }

  final client = HttpClient();
  Future<void> models() async {
    final req = await client.getUrl(origin.resolve('/api/tags'));
    req.followRedirects = false;
    final res = await req.close();
    if (res.statusCode != 200) throw HttpException('inventory');
    final bytes = <int>[];
    await for (final part in res) {
      if (bytes.length + part.length > 1048576) throw FormatException();
      bytes.addAll(part);
    }
    final rows = jsonDecode(utf8.decode(bytes));
    if (rows is! Map || rows['models'] is! List) throw FormatException();
    final names = {
      for (final row in rows['models'])
        if (row is Map) row['name'],
    };
    checks['ollama'] = 'ready';
    for (final e in {
      'chat': model,
      'retrieval': Platform.environment['DAI_RETRIEVAL_MODEL'] ?? model,
      if (Platform.environment.containsKey('DAI_RAG_INDEXER'))
        'embeddings':
            Platform.environment['DAI_EMBED_MODEL'] ?? 'embeddinggemma',
    }.entries) {
      checks[e.key] =
          names.contains(e.value) || names.contains('${e.value}:latest')
          ? 'ready'
          : 'missing';
    }
  }

  await Future.wait([
    if (Platform.environment['DAI_RERANK_URL'] case final String endpoint)
      () async {
        checks['reranker'] = await rerankerHealth(endpoint);
      }(),
    check('git', 'git', ['rev-parse', '--verify', 'HEAD']),
    check('dart', 'dart', ['--version']),
    check('docker', 'docker', ['info', '--format', '{{.Architecture}}']),
    check('compose', 'docker', ['compose', 'version']),
    check('image', 'docker', [
      'image',
      'inspect',
      Platform.environment['DAI_DOCKER_IMAGE'] ?? 'dart:stable',
    ]),
    () async {
      try {
        await models().timeout(const Duration(seconds: 6));
      } on Exception {
        checks['ollama'] = 'unavailable';
      } finally {
        client.close(force: true);
      }
    }(),
  ]);
  if (Platform.environment['DAI_RAG_INDEXER'] case final String binary) {
    checks['indexer'] = await indexerStatus(binary);
    final cache = Platform.environment['DAI_RAG_CACHE'];
    checks['cache'] = cache != null && Directory(cache).isAbsolute
        ? 'ready'
        : 'invalid';
  }
  return {
    'ready': checks.values.every((s) => s == 'ready'),
    'checks': checks,
    'limits': deliveryLimits(),
  };
}

/// Exact input matching prevents replay after a task, role or snapshot change.
class DeliverySession {
  final Directory? dir;
  final int maxCalls, retries;
  final Duration delay;
  int calls = 0;
  final bool _replaying;
  DeliverySession({
    this.dir,
    required this.maxCalls,
    required this.retries,
    this.delay = const Duration(milliseconds: 250),
    bool resume = false,
  }) : _replaying = resume;

  void bind(Packet identity) {
    if (dir == null) return;
    if (FileSystemEntity.typeSync(dir!.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        (dir!.statSync().mode & 63) != 0)
      throw FormatException('Use a private checkpoint directory (chmod 700)');
    final manifest = File('${dir!.path}/run.json');
    final data = jsonEncode(identity);
    if (_replaying) {
      if (FileSystemEntity.typeSync(manifest.path, followLinks: false) !=
              FileSystemEntityType.file ||
          manifest.lengthSync() != utf8.encode(data).length ||
          manifest.readAsStringSync() != data) {
        throw StateError('Checkpoint differs from the current run');
      }
    } else {
      if (dir!.listSync().isNotEmpty)
        throw StateError('Expected empty checkpoint directory');
      manifest.createSync(exclusive: true);
      manifest.writeAsStringSync(data, flush: true);
    }
  }

  void chargeCall() {
    if (calls >= maxCalls) throw StateError('Model call budget exhausted');
    calls++;
  }

  AskWorker wrap(AskWorker worker) => (role, input) async {
    final review = role.contains('review') || role == 'integration';
    final request = jsonEncode([role, input]);
    File? file;
    if (dir != null && !review) {
      // A stable request key also supports concurrent feature workers.
      final key = await Process.start('git', ['hash-object', '--stdin']);
      final out = key.stdout.transform(utf8.decoder).join();
      final err = key.stderr.drain<void>();
      key.stdin.add(utf8.encode(request));
      await key.stdin.close();
      final id = (await out).trim();
      await err;
      if (await key.exitCode != 0 || !RegExp(r'^[0-9a-f]{40,64}$').hasMatch(id))
        throw StateError('Cannot identify checkpoint');
      file = File('${dir!.path}/$id.json');
      if (_replaying &&
          FileSystemEntity.typeSync(file.path, followLinks: false) ==
              FileSystemEntityType.file &&
          file.lengthSync() <= 524288) {
        final row = jsonDecode(file.readAsStringSync());
        if (row is! Map ||
            row['request'] != request ||
            row['answer'] is! Packet)
          throw FormatException('Invalid checkpoint');
        return row['answer'] as Packet;
      }
    }
    for (var attempt = 0; ; attempt++) {
      chargeCall();
      late Packet answer;
      try {
        answer = await worker(role, input);
      } catch (e) {
        if (attempt >= retries ||
            !(e is SocketException ||
                e is TimeoutException ||
                e is TransientModelError))
          rethrow;
        await Future<void>.delayed(delay * (1 << attempt));
        continue;
      }
      if (file != null) {
        final data = jsonEncode({'request': request, 'answer': answer});
        if (utf8.encode(data).length > 524288)
          throw StateError('Checkpoint too large');
        final temp = dir!.createTempSync('write-');
        try {
          File('${temp.path}/row').writeAsStringSync(data, flush: true);
          File('${temp.path}/row').renameSync(file.path);
        } finally {
          temp.deleteSync(recursive: true);
        }
      }
      return answer;
    }
  };
}

class TransientModelError extends StateError {
  final bool hasRetryAfter;
  TransientModelError({this.hasRetryAfter = false}) : super('HTTP error');
}
