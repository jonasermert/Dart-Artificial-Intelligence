import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:eval_dashboard/main.dart';

void main() {
  testWidgets('reject invalid input and compare historical runs', (
    tester,
  ) async {
    await tester.pumpWidget(Dashboard(store: (items, clear) async => items));
    await tester.pumpAndSettle();
    Future<void> submit(String value) async {
      await tester.enterText(find.byType(TextField), value);
      await tester.tap(find.text('Import'));
      await tester.pumpAndSettle();
    }

    await submit('{}');
    expect(find.textContaining('Paste a valid'), findsOneWidget);
    await submit(
      jsonEncode([
        for (final i in [1, 2])
          {
            'schema': 1,
            'time': '2026-01-0${i}T00:00:00Z',
            'version': 'v$i',
            'repeat': 1,
            'suite': ['case'],
            'rows': [
              {'attempt': 1, 'pass': i == 1, 'id': 'case'},
            ],
          },
      ]),
    );
    expect(find.text('Clear history'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -460));
    await tester.pumpAndSettle();
    expect(find.text('Regression'), findsOneWidget);
  });
}
