import 'package:dai_desktop/prompts/prompt_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Batch preview validates input locally and clears stale cards', (
    t,
  ) async {
    await t.pumpWidget(const MaterialApp(home: PromptPage()));
    await t.tap(find.text('Build fields'));
    await t.pumpAndSettle();
    await t.tap(find.text('Preview batch'));
    await t.pumpAndSettle();
    final input = find.byType(TextField);
    expect(t.widget<TextField>(input).controller!.text, contains('"audience"'));
    await t.tap(find.text('Check batch'));
    await t.pumpAndSettle();
    expect(find.textContaining('Check the JSON'), findsOneWidget);
    await t.enterText(
      input,
      '{"schema":1,"rows":[{"id":"a","values":{"topic":"time","audience":"students"}},{"id":"b","values":{"topic":"time","audience":"students"}}]}',
    );
    await t.tap(find.text('Check batch'));
    await t.pumpAndSettle();
    expect(find.textContaining('2 tasks · 1 duplicate'), findsOneWidget);
    expect(find.textContaining('Explain time'), findsWidgets);
    await t.enterText(input, '{}');
    await t.pump();
    expect(find.textContaining('Explain time'), findsNothing);
  });
}
