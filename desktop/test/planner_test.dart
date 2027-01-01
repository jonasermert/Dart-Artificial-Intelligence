import 'dart:io';

import 'package:dai_desktop/knowledge/knowledge_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Time plan opens locally without a question and clears on edits',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: KnowledgePage(model: 'offline')),
      );
      final folder = find.byType(TextField).first;
      await t.enterText(folder, Directory('../examples/agenda').absolute.path);
      await t.runAsync(() async {
        final action =
            t
                    .widget<OutlinedButton>(
                      find.widgetWithText(OutlinedButton, 'Time plan'),
                    )
                    .onPressed!
                as Future<void> Function();
        await action();
      });
      await t.pumpAndSettle();
      expect(find.textContaining('Time plan (3)'), findsOneWidget);
      expect(find.textContaining('09:00–09:30  notes.md:5'), findsOneWidget);
      expect(
        t
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Review and ask'),
            )
            .onPressed,
        isNull,
      );
      await t.enterText(folder, 'another');
      await t.pumpAndSettle();
      expect(find.textContaining('Time plan (3)'), findsNothing);
      expect(find.textContaining('09:00–09:30  notes.md:5'), findsNothing);
    },
  );
}
