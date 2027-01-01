/// Inclusive five-point threshold, allowing floating point round-off only.
bool withinTolerance(num delta) => delta.isFinite && delta >= -0.05 - 1e-12;

Map<String, num> retrievalDelta(Map base, Map adaptive) {
  if (base['tasks'] is! int ||
      base['tasks'] < 1 ||
      base['files'] is! int ||
      base['files'] < 1) {
    throw FormatException('Missing benchmark size');
  }
  for (final key in [
    'commit',
    'suite',
    'mode',
    'files',
    'tasks',
    'embeddingModel',
    'retrievalModel',
  ]) {
    if (base[key] != adaptive[key])
      throw FormatException('Incomparable retrieval field: $key');
  }
  if (base['strategy'] != 'standard' || adaptive['strategy'] != 'adaptive') {
    throw FormatException('Unexpected retrieval strategies');
  }
  final result = <String, num>{};
  for (final key in [
    'recall@3',
    'mrr@3',
    'ndcg@3',
    'p95Ms',
    'chatRetries',
    'empty',
    'corrections',
    'rejected',
  ]) {
    final a = base[key], b = adaptive[key];
    if (a is! num ||
        b is! num ||
        !a.isFinite ||
        !b.isFinite ||
        a < 0 ||
        b < 0 ||
        (key.endsWith('@3') ? a > 1 || b > 1 : a is! int || b is! int)) {
      throw FormatException('Invalid retrieval metric: $key');
    }
    result[key] = b - a;
  }
  return result;
}

bool passesDelta(Map<String, num> delta) =>
    withinTolerance(delta['recall@3']!) && withinTolerance(delta['mrr@3']!);
