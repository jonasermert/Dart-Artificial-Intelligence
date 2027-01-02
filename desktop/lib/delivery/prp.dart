/// Compile reviewed context to a draft. The queue validator owns IDs, priority,
/// dependency order, event history and the aggregate size limit.
typedef _Json = Map<String, dynamic>;

const _shared = [
  'repository',
  'commit',
  'issue',
  'orderHash',
  'goal',
  'scope',
  'criteria',
  'limits',
  'tests',
  'example',
  'documentation',
];
const _steps = ['red', 'green', 'refactor'];

void validatePrp(dynamic context) {
  const keys = [..._shared, ..._steps];
  if (context is! _Json || context.length != keys.length) {
    throw const FormatException('Expected complete PRP context.');
  }
  for (final key in keys) {
    final value = context[key];
    if (value is! String || value.trim().isEmpty || value.contains('\x00')) {
      throw FormatException('Invalid PRP field $key.');
    }
  }
  if (!RegExp(r'^[a-zA-Z0-9_-]+/[a-zA-Z0-9_-][a-zA-Z0-9_.-]*$')
          .hasMatch(context['repository']) ||
      !RegExp(r'^[a-f0-9]{40}$').hasMatch(context['commit']) ||
      !RegExp(r'^[a-f0-9]{64}$').hasMatch(context['orderHash']) ||
      !RegExp(r'^[1-9][0-9]{0,9}$').hasMatch(context['issue'])) {
    throw const FormatException(
      'Invalid PRP repository, revision or order reference.',
    );
  }
}

_Json compilePrp(dynamic plan) {
  if (plan is! _Json ||
      plan['schema'] != 'delivery.prp.v1' ||
      plan.length != _shared.length + 2 ||
      plan['slices'] is! List) {
    throw const FormatException('Expected delivery.prp.v1 with slices.');
  }
  final issues = <_Json>[];
  for (final row in plan['slices']) {
    if (row is! _Json || row.length != 8) {
      throw const FormatException('Invalid PRP slice.');
    }
    issues.add({
      for (final key in ['id', 'title', 'priority', 'needs']) key: row[key],
      'acceptance': row['behavior'],
      'prp': {
        for (final key in _shared) key: plan[key],
        for (final key in _steps) key: row[key],
      },
    });
  }
  return {'schema': 1, 'issues': issues, 'events': []};
}
