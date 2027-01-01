import 'dart:convert';
import 'dart:io';

import 'package:dai_desktop/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'Imported review profile matches CLI and rejects invalid replacements',
    (t) async {
      final path = File('../examples/review.json').absolute.path;
      final result = await t.runAsync(
        () => Process.run('dart', [
          'agent.dart',
          '--profile',
          path,
          '--dir',
          '.',
          '--plan',
        ], workingDirectory: '..'),
      );
      expect(result!.exitCode, 0, reason: result.stderr.toString());
      final cli = jsonDecode(result.stdout as String);
      await t.pumpWidget(const DaiApp());
      Future<void> tap(String label) async {
        final item = find.text(label);
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await t.enterText(
        find.byType(TextField).first,
        File(path).readAsStringSync(),
      );
      await tap('Profil laden');
      expect(find.text('Sitzung öffnen oder anlegen (optional)'), findsNothing);
      await t.enterText(find.byType(TextField).last, Directory.current.path);
      await t.pumpAndSettle();
      expect(find.text('Sitzungen durchsuchen'), findsNothing);
      expect(find.text(cli['tools'].join(' · ')), findsOneWidget);
      expect(
        find.textContaining('${cli['model']} · Nur lesen · Team · Streaming'),
        findsOneWidget,
      );
      expect(
        t
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Schreibvorschläge erlauben'),
            )
            .onChanged,
        isNull,
      );
      await t.enterText(
        find.byType(TextField).first,
        '{"schema":1,"write":true}',
      );
      await tap('Profil laden');
      expect(find.text('Profil entfernen'), findsOneWidget);
      expect(find.text(cli['tools'].join(' · ')), findsOneWidget);
      await tap('Chat öffnen');
      expect(find.textContaining('3 Werkzeuge'), findsOneWidget);
      await tap('Chat wechseln');
      await tap('Profil entfernen');
      expect(
        find.text('Sitzung öffnen oder anlegen (optional)'),
        findsOneWidget,
      );
    },
  );
}
