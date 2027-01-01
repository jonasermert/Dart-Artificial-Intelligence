import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dai_desktop/main.dart';

void main() {
  testWidgets('Target reduces the request count before confirmation', (
    t,
  ) async {
    await t.pumpWidget(const DaiApp());
    await t.tap(find.byTooltip('Workflows'));
    await t.pumpAndSettle();
    await t.enterText(
      find.byType(TextField).first,
      File('../examples/parallel.json').absolute.path,
    );
    await t.tap(find.text('Preview steps'));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownButton<int>));
    await t.pumpAndSettle();
    await t.drag(find.text('Request limit  12').last, const Offset(0, 600));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Request limit  1').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Request limit  1').last);
    await t.pumpAndSettle();
    expect(find.textContaining('Request limit exceeded'), findsOneWidget);
    await t.tap(find.byType(DropdownButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Target  risks').last);
    await t.pumpAndSettle();
    expect(find.text('benefits'), findsNothing);
    expect(find.textContaining('Request limit exceeded'), findsNothing);
  });
  testWidgets('Workflow preview, consent and stale path invalidation', (
    t,
  ) async {
    await t.pumpWidget(const DaiApp());
    await t.tap(find.byTooltip('Workflows'));
    await t.pumpAndSettle();
    await t.enterText(
      find.byType(TextField).first,
      File('../examples/notes.json').absolute.path,
    );
    await t.tap(find.text('Preview steps'));
    await t.pumpAndSettle();
    expect(find.text('extract'), findsOneWidget);
    await t.enterText(find.byType(TextField).last, 'some notes');
    await t.ensureVisible(find.text('Run workflow'));
    await t.tap(find.text('Run workflow'));
    await t.pumpAndSettle();
    expect(find.text('Confirm run'), findsOneWidget);
    await t.tap(find.text('Back'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).first, 'other.json');
    await t.pumpAndSettle();
    expect(find.text('Run workflow'), findsNothing);
  });
}
