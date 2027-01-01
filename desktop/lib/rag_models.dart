import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef Vector = List<double>;

Vector unitVector(Object? raw) {
  if (raw is! List ||
      raw.isEmpty ||
      raw.length > 8192 ||
      raw.any((n) => n is! num))
    throw FormatException('Invalid embedding size');
  final values = raw.cast<num>().map((n) => n.toDouble()).toList();
  final norm = sqrt(values.fold<double>(0, (sum, x) => sum + x * x));
  if (!norm.isFinite || norm == 0)
    throw FormatException('Invalid embedding norm');
  return [for (final x in values) x / norm];
}

Uri modelOrigin(String raw) {
  final uri = Uri.parse(raw);
  if (!['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !['', '/'].contains(uri.path)) {
    throw FormatException('Expected model HTTP(S) origin');
  }
  return uri;
}

// Only embedding and ranking requests are safe to replay.
Future<Object?> _post(Uri endpoint, Object payload) async {
  const budget = Duration(seconds: 90);
  final clock = Stopwatch()..start();
  final bytes = utf8.encode(jsonEncode(payload));
  for (var attempt = 0; ; attempt++) {
    final remaining = budget - clock.elapsed;
    if (remaining <= Duration.zero)
      throw HttpException('Model deadline exceeded');
    try {
      return await _postOnce(endpoint, bytes, remaining);
    } on _Busy catch (error) {
      final delay = error.delay ?? Duration(milliseconds: 250 << attempt);
      if (attempt >= 2 || delay >= budget - clock.elapsed) {
        throw HttpException('Model HTTP ${error.status}');
      }
      await Future<void>.delayed(delay);
    }
  }
}

class _Busy implements Exception {
  final int status;
  final Duration? delay;
  _Busy(this.status, this.delay);
}

Future<Object?> _postOnce(
  Uri endpoint,
  List<int> payload,
  Duration timeout,
) async {
  final client = HttpClient();
  Future<Object?> send() async {
    final req = await client.postUrl(endpoint);
    req.followRedirects = false;
    req.headers.contentType = ContentType.json;
    req.add(payload);
    final res = await req.close();
    if (const {429, 502, 503, 504}.contains(res.statusCode)) {
      final values = res.headers['retry-after'];
      if (values == null) throw _Busy(res.statusCode, null);
      if (values.length == 1 && RegExp(r'^\d+$').hasMatch(values.single)) {
        final seconds = int.tryParse(values.single);
        if (seconds != null && seconds < 90) {
          throw _Busy(res.statusCode, Duration(seconds: seconds));
        }
      }
      // Do not guess when an unsupported Retry-After value expires.
    }
    if (res.statusCode != 200)
      throw HttpException('Model HTTP ${res.statusCode}');
    final bytes = <int>[];
    await for (final part in res) {
      if (bytes.length + part.length > 8 * 1024 * 1024)
        throw FormatException('Oversized model response');
      bytes.addAll(part);
    }
    return jsonDecode(utf8.decode(bytes));
  }

  try {
    return await send().timeout(timeout);
  } finally {
    client.close(force: true);
  }
}

class RagModels {
  final Uri origin;
  final String model;
  final Uri? reranker;
  RagModels(this.origin, this.model, this.reranker);

  Future<List<Vector>> embed(List<String> input) async {
    final body = await _post(origin.resolve('/api/embed'), {
      'model': model,
      'input': input,
      'truncate': false,
    }) as Map;
    final vectors = (body['embeddings'] as List).map(unitVector).toList();
    if (vectors.length != input.length ||
        vectors.any((v) => v.length != vectors.first.length)) {
      throw FormatException('Inconsistent embedding batch');
    }
    return vectors;
  }

  Future<List<String>> rerank(
    String query,
    Map<String, String> candidates,
  ) async {
    final paths = candidates.keys.toList();
    if (reranker == null || paths.isEmpty) return paths;
    final result = await _post(reranker!.resolve('/rerank'), {
      'query': query,
      'texts': candidates.values.toList(),
    }) as List;
    final scores = <int, double>{};
    for (final item in result) {
      final i = item['index'] as int;
      final score = (item['score'] as num).toDouble();
      if (i < 0 ||
          i >= paths.length ||
          scores.containsKey(i) ||
          !score.isFinite)
        throw FormatException('Invalid reranking');
      scores[i] = score;
    }
    if (scores.length != paths.length)
      throw FormatException('Incomplete ranking');
    final order = scores.keys.toList()
      ..sort((a, b) {
        final diff = scores[b]!.compareTo(scores[a]!);
        return diff == 0 ? a.compareTo(b) : diff;
      });
    return [for (final i in order) paths[i]];
  }
}
