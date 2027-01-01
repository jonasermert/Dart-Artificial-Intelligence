import 'dart:convert';

import '../../cli/delivery/delivery_gate.dart';
import '../../packages/dart_evals/lib/dart_evals.dart';

/// Synthetic votes and model responses for isolated smoke tests only.
Future<DeliveryEvaluation> evaluationFixture({
  bool Function(Data patch)? accept,
  String answer = '42',
}) async {
  final baseline = await Runner().run(
    [Task('answer', 'Return 42', '42')],
    (_) async => '42',
    version: 'base',
    record: true,
  );
  final review = {
    'source': '2025-01-01T00:00:00Z',
    'judgeVersion': 'independent',
    'labels': [
      for (var i = 0; i < 30; i++)
        {'id': 'case-$i', 'attempt': 1, 'human': i.isEven, 'judge': i.isEven},
    ],
  };
  return DeliveryEvaluation(baseline, review, 'builder', 'independent', (
    model,
    prompt,
  ) async {
    if (model == 'builder') return answer;
    final input = jsonDecode(prompt.substring(prompt.indexOf('Input: ') + 7));
    final ok =
        input['question'] == 'Return 42' ||
        (accept?.call(jsonDecode(input['candidate'])) ?? true);
    return jsonEncode({'pass': ok, 'reason': 'fixture comparison'});
  });
}
