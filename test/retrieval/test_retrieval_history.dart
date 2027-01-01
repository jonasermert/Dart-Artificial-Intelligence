import '../../tool/retrieval/retrieval_history.dart';

void main() {
  Map report(String first, String second) => {
    'suite': 'development',
    'mode': 'offline',
    'strategy': 'standard',
    'files': 3,
    'tasks': 2,
    'results': [
      {
        'task': 'one',
        'expected': ['a', 'b'],
        'top3': ['a', first],
      },
      {
        'task': 'two',
        'expected': ['b'],
        'top3': [second],
      },
    ],
  };
  final old = report('b', 'c'), now = report('c', 'b');
  final lost = lostHits(old, now).single;
  if (lost['task'] != 'one' ||
      lost['lost'].single != 'b' ||
      lostHits(old, old).isNotEmpty)
    throw StateError('Incorrect loss detection');
  for (final broken in [
    {...now, 'mode': 'live'},
    {...now, 'results': []},
    report('a', 'c'),
    report('c', 'b')..['results'][0]['expected'] = ['b'],
  ]) {
    try {
      lostHits(old, broken);
      throw StateError('Accepted unrelated report');
    } on FormatException {
      continue;
    }
  }
  print('Cross-commit losses and invalid comparisons checked.');
}
