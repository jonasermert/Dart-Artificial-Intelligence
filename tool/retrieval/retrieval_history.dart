import 'dart:convert';

/// Compare matching suites across commits. A new hit cannot cancel a lost hit.
List<Map<String, dynamic>> lostHits(Map previous, Map current) {
  for (final key in [
    'suite',
    'mode',
    'strategy',
    'files',
    'tasks',
    'embeddingModel',
    'retrievalModel',
  ]) {
    if (previous[key] != current[key])
      throw FormatException('Different benchmark field: $key');
  }
  Map<String, Set<String>> hits(Map report) {
    final rows = report['results'];
    if (rows is! List || rows.isEmpty || rows.length != report['tasks'])
      throw FormatException('Incomplete baseline');
    final byTask = <String, Set<String>>{};
    final names = <String>{};
    for (final row in rows) {
      if (row is! Map ||
          row['task'] is! String ||
          row['top3'] is! List ||
          row['expected'] is! List ||
          !names.add(row['task']))
        throw FormatException('Missing or duplicate benchmark labels');
      final paths = row['top3'] as List;
      final expected = row['expected'] as List;
      if (expected.isEmpty ||
          paths.length > 3 ||
          paths.toSet().length != paths.length ||
          [...expected, ...paths].any((p) => p is! String))
        throw FormatException('Invalid paths');
      final key = jsonEncode([row['task'], expected.toSet().toList()..sort()]);
      if (byTask.containsKey(key))
        throw FormatException('Duplicate benchmark case');
      byTask[key] = paths.cast<String>().where(expected.contains).toSet();
    }
    return byTask;
  }

  final before = hits(previous), after = hits(current);
  if (before.length != after.length || !before.keys.every(after.containsKey))
    throw FormatException('Changed benchmark labels');
  return [
    for (final key in before.keys)
      if (!after[key]!.containsAll(before[key]!))
        {
          'task': jsonDecode(key)[0],
          'lost': before[key]!.difference(after[key]!).toList(),
        },
  ];
}
