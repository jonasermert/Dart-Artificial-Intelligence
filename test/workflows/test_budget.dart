import '../../cli/batch.dart';
import '../../cli/workflow.dart';
import '../check.dart' show check;

Future<void> main() async {
  final flow = Workflow.read('examples/parallel.json');
  flow.select('risks').checkBudget(1);
  for (final args in [
    ['--max-requests', '0'],
    ['--max-requests', 'invalid'],
    ['--max-requests', '2', '--max-requests', '3'],
  ]) {
    try {
      takeBudget(args);
      throw StateError('Accepted malformed limit');
    } on FormatException {
      continue;
    }
  }
  for (final operation in <Future<dynamic> Function()>[
    () => flow.run(
      origin: Uri.parse('http://127.0.0.1:1'),
      model: 'x',
      json: false,
      maxRequests: 2,
    ),
    () => batchCommand(
      'examples/notes.json',
      'examples/notes.jsonl',
      print,
      maxRequests: 3,
    ),
    () => evaluateWorkflow(
      'examples/decision.json',
      'examples/decisions.jsonl',
      checkOnly: true,
      maxRequests: 1,
    ),
  ]) {
    try {
      await operation();
      throw Exception('Budget ignored');
    } on StateError catch (e) {
      check(e.message.contains('limit exceeded'));
    }
  }
  print('Request caps passed.');
}
