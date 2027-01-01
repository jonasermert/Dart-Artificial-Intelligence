import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dai_desktop/main.dart';

void main() {
  testWidgets(
    'Evidence stays local until confirmation and edits invalidate it',
    (t) async {
      await t.pumpWidget(const DaiApp());
      await t.tap(find.byTooltip('Knowledge'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byType(TextField).first,
        Directory('../examples/knowledge').absolute.path,
      );
      await t.enterText(
        find.byKey(const Key('knowledge-question')),
        'greenhouse',
      );
      final ask = find.widgetWithText(FilledButton, 'Review and ask');
      expect(t.widget<FilledButton>(ask).onPressed, isNull);
      await t.runAsync(() async {
        final callback =
            t
                    .widget<OutlinedButton>(
                      find.widgetWithText(OutlinedButton, 'Preview offline'),
                    )
                    .onPressed!
                as Future<void> Function();
        await callback();
      });
      await t.pumpAndSettle();
      expect(find.text('garden.md · line 3'), findsOneWidget);
      await t.tap(ask);
      await t.pumpAndSettle();
      expect(find.text('Send to Ollama'), findsOneWidget);
      await t.tap(find.text('Back'));
      await t.pumpAndSettle();
      await t.runAsync(() async {
        final callback =
            t
                    .widget<OutlinedButton>(
                      find.widgetWithText(OutlinedButton, 'Offline brief'),
                    )
                    .onPressed!
                as Future<void> Function();
        await callback();
      });
      await t.pumpAndSettle();
      expect(find.textContaining('# Source extracts'), findsOneWidget);
      expect(t.widget<FilledButton>(ask).onPressed, isNull);
      await t.enterText(
        find.byKey(const Key('knowledge-question')),
        'workshop',
      );
      await t.pump();
      expect(t.widget<FilledButton>(ask).onPressed, isNull);
    },
  );
}
