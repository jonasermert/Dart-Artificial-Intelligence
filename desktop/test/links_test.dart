import 'dart:io';

import 'package:dai_desktop/knowledge/knowledge_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Local audit shows locations without destinations and resets on edit',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: KnowledgePage(model: 'offline')),
      );
      final folder = find.byType(TextField).first;
      final button = find.widgetWithText(OutlinedButton, 'Audit links');
      expect(t.widget<OutlinedButton>(button).onPressed, isNull);
      await t.enterText(
        folder,
        Directory('../examples/links/after').absolute.path,
      );
      await t.pumpAndSettle();
      t.widget<OutlinedButton>(button).onPressed!();
      await t.pump();
      for (
        var attempt = 0;
        attempt < 100 && t.widget<OutlinedButton>(button).onPressed == null;
        attempt++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(find.textContaining('Local links: 3 · Broken: 2'), findsOneWidget);
      expect(
        find.textContaining('guide.md · line 3 · missing-file'),
        findsOneWidget,
      );
      expect(find.textContaining('old.md'), findsNothing);
      final suggest = find.widgetWithText(OutlinedButton, 'Suggest link fixes');
      t.widget<OutlinedButton>(suggest).onPressed!();
      await t.pump();
      for (
        var attempt = 0;
        attempt < 100 && t.widget<OutlinedButton>(suggest).onPressed == null;
        attempt++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(find.textContaining('guide.md#setup'), findsOneWidget);
      expect(find.textContaining('old.md'), findsNothing);
      await t.enterText(folder, '');
      await t.pumpAndSettle();
      expect(find.textContaining('guide.md#setup'), findsNothing);
    },
  );
}
