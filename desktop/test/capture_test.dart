import 'dart:io';

import 'package:dai_desktop/knowledge/knowledge_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Privacy review opens locally without a question and clears on edits',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(home: KnowledgePage(model: 'offline')),
      );
      final folder = find.byType(TextField).first;
      final path = await t.runAsync(() async {
        final dir = Directory.systemTemp.createTempSync();
        addTearDown(() => dir.deleteSync(recursive: true));
        File('${dir.path}/sources.json')
            .writeAsStringSync('{"schema":1,"files":["note.md"]}');
        File('${dir.path}/note.md').writeAsStringSync(
          '# 2027-01-08 · Trial\n## Changes\n- person@example.invalid',
        );
        return dir.path;
      });
      await t.enterText(folder, path!);
      await t.runAsync(() async {
        final action =
            t
                    .widget<OutlinedButton>(
                      find.widgetWithText(OutlinedButton, 'Privacy review'),
                    )
                    .onPressed!
                as Future<void> Function();
        await action();
      });
      await t.pumpAndSettle();
      expect(find.textContaining('Potential findings (1)'), findsOneWidget);
      expect(find.textContaining('person@example.invalid'), findsNothing);
      expect(find.textContaining('Source 1 · line 3 · email'), findsOneWidget);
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
      expect(find.textContaining('Potential findings (1)'), findsNothing);
      expect(find.textContaining('Source 1 · line 3 · email'), findsNothing);
    },
  );
}
