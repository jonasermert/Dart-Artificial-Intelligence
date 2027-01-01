import 'dart:io';

import 'package:dai_desktop/knowledge/knowledge_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Compare offline opens locally without a question and clears on edits',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: KnowledgePage(model: 'offline')),
      );
      final folder = find.byType(TextField).first;
      await t.enterText(
        folder,
        Directory('../examples/changes/after').absolute.path,
      );
      final earlier = find.byType(TextField).at(1);
      await t.enterText(
        earlier,
        Directory('../examples/changes/before').absolute.path,
      );
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final action =
            t
                    .widget<OutlinedButton>(
                      find.widgetWithText(OutlinedButton, 'Compare offline'),
                    )
                    .onPressed!
                as Future<void> Function();
        await action();
      });
      await t.pumpAndSettle();
      expect(find.textContaining('# Document changes'), findsOneWidget);
      expect(find.textContaining('+ 3  Doors open at 10:00.'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Review and ask'),
            )
            .onPressed,
        isNull,
      );
      await t.enterText(earlier, 'another');
      await t.pumpAndSettle();
      expect(find.textContaining('# Document changes'), findsNothing);
      expect(find.textContaining('+ 3  Doors open at 10:00.'), findsNothing);
    },
  );
}
