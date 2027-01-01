import '../../cli/batch.dart';
import '../check.dart' show check;

void main() {
  final a = {
    'total': 2,
    'passed': 1,
    'mismatches': 1,
    'errors': 0,
    'caseSet': 'a' * 64,
    'cases': [
      {'id': 'one', 'status': 'passed'},
      {'id': 'two', 'status': 'mismatch'},
    ],
  };
  final b = {
    ...a,
    'cases': [
      {'id': 'two', 'status': 'passed'},
      {'id': 'one', 'status': 'mismatch'},
    ],
  };
  final diff = compareReports(a, b);
  check(
    diff['regressions'].single == 'one' && diff['improvements'].single == 'two',
  );
  for (final bad in [
    {...b, 'total': 3},
    {...b, 'caseSet': 'b' * 64},
    {...b, 'cases': []},
  ]) {
    try {
      compareReports(a, bad);
      throw StateError('Accepted malformed report');
    } on FormatException {
      continue;
    }
  }
  print('Regression comparison passed.');
}
