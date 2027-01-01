import 'package:dai_desktop/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Offline prompts regenerate fields and clear stale output', (
    t,
  ) async {
    await t.pumpWidget(const DaiApp());
    await t.tap(find.byTooltip('Prompt templates'));
    await t.pumpAndSettle();
    await t.tap(find.text('Build fields'));
    await t.pump();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    await t.enterText(fields.at(1), 'orbits');
    await t.pump();
    await t.enterText(fields.last, 'students');
    await t.pump();
    await t.tap(find.text('Render offline'));
    await t.pump();
    expect(find.text('Explain orbits to students.'), findsOneWidget);
    await t.enterText(fields.last, 'teachers');
    await t.pump();
    expect(find.text('Explain orbits to students.'), findsNothing);
    await t.tap(find.text('Workflow JSON'));
    await t.pump();
    expect(find.textContaining('"steps"'), findsOneWidget);
    await t.enterText(fields.first, 'New {{field}}');
    await t.pump();
    expect(fields, findsOneWidget);
    expect(find.textContaining('"steps"'), findsNothing);
  });
}
