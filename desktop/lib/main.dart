import 'package:material_ui/material_ui.dart';

import 'chat/chat.dart';

void main() => runApp(const DaiApp());

class DaiApp extends StatelessWidget {
  const DaiApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'dai',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      colorSchemeSeed: const Color(0xff76e0cc),
      scaffoldBackgroundColor: const Color(0xff11151b),
      useMaterial3: true,
    ),
    home: const Chat(),
  );
}
