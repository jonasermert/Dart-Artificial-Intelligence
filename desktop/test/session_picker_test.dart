import 'dart:io';

import 'package:dai_desktop/chat/chat.dart';
import 'package:dai_desktop/core/core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Only a deliberate selection applies a preview to chat setup', (
    t,
  ) async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final name in ['travel', 'work']) {
      await Session(name, dir.path).save([
        {'role': 'user', 'content': 'question $name'},
        {'role': 'assistant', 'content': 'reply $name'},
      ]);
    }
    await t.pumpWidget(MaterialApp(home: Chat(home: dir.path)));
    Future<void> tap(String label) async {
      final item = find.text(label);
      await t.ensureVisible(item);
      await t.pumpAndSettle();
      await t.tap(item);
      await t.pumpAndSettle();
    }

    await tap('Sitzungen durchsuchen');
    expect(find.text('question travel'), findsNothing);
    expect(find.text('work'), findsOneWidget);
    await t.enterText(find.byType(TextFormField), 'TRAV');
    await t.pumpAndSettle();
    expect(find.text('work'), findsNothing);
    await tap('travel');
    expect(find.text('reply travel'), findsOneWidget);
    await tap('Abbrechen');
    expect(find.text('travel'), findsNothing);
    await tap('Sitzungen durchsuchen');
    await tap('work');
    await tap('Auswählen');
    expect(find.text('Neuer Chat'), findsOneWidget);
    expect(find.text('reply work'), findsNothing);
    await tap('Chat öffnen');
    expect(find.text('reply work'), findsOneWidget);
    expect(find.text('reply travel'), findsNothing);
    await t.tap(find.byTooltip('Kontext prüfen'));
    await t.pumpAndSettle();
    expect(find.text('reply work'), findsNWidgets(2));
    await tap('8');
    await tap('Ohne Verlauf');
    expect(find.text('Keine früheren Nachrichten.'), findsOneWidget);
    await tap('Übernehmen');
    expect(find.text('reply work'), findsOneWidget);
  });
}
