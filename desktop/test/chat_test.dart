import 'package:flutter_test/flutter_test.dart';
import 'package:dai_desktop/main.dart';

void main() {
  testWidgets('Öffnen und wechseln', (t) async {
    await t.pumpWidget(const DaiApp());
    await t.ensureVisible(find.text('Chat öffnen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Chat öffnen'));
    await t.pumpAndSettle();
    expect(find.text('Ohne Dateizugriff'), findsOneWidget);
    expect(find.textContaining('Bereit'), findsOneWidget);
    await t.tap(find.byTooltip('Aktivität'));
    await t.pumpAndSettle();
    expect(find.textContaining('Bereit'), findsNothing);
    await t.tap(find.text('Chat wechseln'));
    await t.pumpAndSettle();
    expect(find.text('Neuer Chat'), findsOneWidget);
  });
}
