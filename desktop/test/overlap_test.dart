import 'dart:io';

import 'package:dai_desktop/knowledge/knowledge_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Overlap threshold is validated and resets previous results', (
    t,
  ) async {
    t.view.physicalSize = const Size(1200, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      const MaterialApp(home: KnowledgePage(model: 'offline')),
    );
    final folder = find.byType(TextField).first;
    final threshold = find.byKey(const Key('overlap-threshold'));
    final button = find.widgetWithText(
      OutlinedButton,
      'Find similar documents',
    );
    bool enabled() => t.widget<OutlinedButton>(button).onPressed != null;
    expect(enabled(), isFalse);
    expect(t.widget<TextField>(threshold).controller!.text, '70');
    await t.enterText(folder, Directory('../examples/overlap').absolute.path);
    await t.pumpAndSettle();
    expect(enabled(), isTrue);

    Future<void> run(String minimum, String expected) async {
      await t.enterText(threshold, minimum);
      await t.pumpAndSettle();
      expect(find.textContaining('Document overlap'), findsNothing);
      expect(enabled(), isTrue);
      t.widget<OutlinedButton>(button).onPressed!();
      await t.pump();
      if (!enabled()) {
        expect(t.widget<TextField>(threshold).enabled, isFalse);
      }
      for (var attempt = 0; attempt < 150 && !enabled(); attempt++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(find.textContaining(expected), findsOneWidget);
    }

    await run('70', 'Document overlap · 70% minimum · 1 pairs');
    expect(
      find.textContaining('71% · original.md ↔ revised.md'),
      findsOneWidget,
    );
    expect(find.textContaining('morning'), findsNothing);
    await run('71', 'Document overlap · 71% minimum · 1 pairs');
    await run('72', 'Document overlap · 72% minimum · 0 pairs');
    expect(find.textContaining('original.md'), findsNothing);

    for (final invalid in ['', '0', '101', 'not a number']) {
      await t.enterText(threshold, invalid);
      await t.pumpAndSettle();
      expect(enabled(), isFalse);
      expect(find.text('Enter a whole number from 1 to 100.'), findsOneWidget);
      expect(find.textContaining('Document overlap'), findsNothing);
    }
    await run('100', 'Document overlap · 100% minimum · 0 pairs');
    await t.enterText(folder, '');
    await t.pumpAndSettle();
    expect(enabled(), isFalse);
    expect(find.textContaining('Document overlap'), findsNothing);
  });
}
