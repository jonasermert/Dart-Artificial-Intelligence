import 'package:dart_evals/dart_evals.dart';

Future<void> main() async {
  final runner = Runner(
    custom: {
      'near': (actual, expected) {
        final number = double.tryParse(actual);
        return number != null &&
            (number - double.parse(expected)).abs() <= 0.001;
      },
    },
  );
  final suite = [
    Task('rounding-1', 'Return the measurement', '96.124991', rule: 'near'),
  ];
  final a = await runner.run(
    suite,
    (_) async => '96.125',
    version: 'fixture-a',
    record: true,
  );
  final b = await runner.run(suite, (_) async => '96.2', version: 'fixture-b');
  print(compare(a, b));
  print(runner.replay(a)['passed']);
}
