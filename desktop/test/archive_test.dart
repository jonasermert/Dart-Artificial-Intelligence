import 'dart:io';

import 'package:dai_desktop/chat/chat.dart';
import 'package:dai_desktop/core/core.dart';
import 'package:dai_desktop/chat/archive_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Restore requires a fresh preview after editing the target', (
    t,
  ) async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = Session('pilot', dir.path);
    await a.save([
      {'role': 'user', 'content': 'question'},
      {'role': 'assistant', 'content': 'reply'},
    ]);
    final backup = SessionArchive.export(a, dir);
    await t.pumpWidget(MaterialApp(home: Chat(home: dir.path)));
    Future<void> tap(String label) async {
      final item = find.text(label).last;
      await t.ensureVisible(item);
      await t.pumpAndSettle();
      await t.tap(item);
      await t.pumpAndSettle();
    }

    await tap('Sicherung einlesen');
    final fields = find.descendant(
      of: find.byType(ArchiveDialog),
      matching: find.byType(TextField),
    );
    await t.enterText(fields.first, 'pilot');
    await t.enterText(fields.last, backup.path);
    await tap('Vorschau');
    expect(find.text('Name bereits belegt.'), findsOneWidget);
    await t.enterText(fields.first, 'copy');
    await tap('Vorschau');
    expect(find.text('Wiederherstellen'), findsOneWidget);
    expect(Session('copy', dir.path).occupied, isFalse);
    await t.enterText(fields.first, 'changed');
    await t.pumpAndSettle();
    expect(find.text('Wiederherstellen'), findsNothing);
    await tap('Vorschau');
    await tap('Wiederherstellen');
    expect(Session('changed', dir.path).recent(), a.recent());
    expect(find.text('changed'), findsOneWidget);
  });
}
