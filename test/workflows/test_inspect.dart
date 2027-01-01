import '../../cli/workflow.dart';
import '../check.dart' show check;

void main() {
  final flow = Workflow.parse({
    'schema': 1,
    'steps': [
      {
        'id': 'end',
        'prompt': 'private',
        'needs': ['stdin'],
      },
      {'id': 'unused', 'prompt': 'other'},
      {
        'id': 'final',
        'prompt': 'finish',
        'needs': ['end'],
      },
    ],
  });
  final info = flow.inspection();
  check(
    info['directInput'].single == 'end' &&
        info['indirectInput'].single == 'final' &&
        info['unused'].single == 'unused',
  );
  check(
    flow.diagram().contains('n1 --> n3') && !flow.diagram().contains('private'),
  );
  check(!info.toString().contains('private'));
  print('Dependency inspection passed.');
}
