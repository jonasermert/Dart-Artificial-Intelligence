import 'dart:convert';

import 'package:dart_evals/dart_evals.dart';
import 'package:material_ui/material_ui.dart';

import 'history.dart';
import 'native.dart' if (dart.library.js_interop) 'browser.dart';

void main() => runApp(const Dashboard(store: persist));

class Dashboard extends StatelessWidget {
  final History store;
  const Dashboard({super.key, required this.store});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.orange,
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xff111214),
    ),
    home: Reports(store: store),
  );
}

class Reports extends StatefulWidget {
  final History store;
  const Reports({super.key, required this.store});
  @override
  State<Reports> createState() => _ReportsState();
}

class _ReportsState extends State<Reports> {
  final input = TextEditingController();
  final history = <Data>[];
  int current = 0;
  bool failures = false;
  String? error;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  bool busy = false;
  @override
  void initState() {
    super.initState();
    save([]);
  }

  Future<void> save(List<Data> batch, {bool clear = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final items = await widget.store(batch, clear);
      if (!mounted) return;
      setState(() {
        history
          ..clear()
          ..addAll(items);
        current = history.isEmpty ? 0 : history.length - 1;
        if (clear) failures = false;
        if (clear || batch.isNotEmpty) input.clear();
      });
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'SQLite unavailable. Check storage permissions and sqlite3.wasm, then reload.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete all saved runs?'),
        content: const Text(
          'This removes all dashboard history on this device for this site, including other tabs.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete all'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await save([], clear: true);
  }

  void add() {
    try {
      final source = jsonDecode(input.text);
      final batch = [
        for (final item in source is List ? source : [source])
          compactReport(item),
      ];
      if (batch.isEmpty) throw FormatException();
      save(batch);
    } catch (_) {
      setState(
        () => error = 'Paste a valid eval report or a JSON array of reports.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = history.isEmpty ? null : history[current];
    final rows = active == null ? <Data>[] : entries(active);
    final scores = rates(rows);
    final stats = rows.isEmpty ? null : summary(rows);
    Data? delta;
    if (current > 0) {
      try {
        delta = compare(history[current - 1], history[current]);
      } on FormatException {
        delta = null;
      }
    }
    final typography = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  'DAI    /    MODEL QUALITY',
                  style: TextStyle(
                    color: Colors.orangeAccent,
                    letterSpacing: 2,
                  ),
                ),
                const SizedBox(height: 12),
                Text('Evaluation history', style: typography.headlineLarge),
                const SizedBox(height: 8),
                const Text(
                  'Paste a dai eval report or a JSON array. SQLite saves scores locally, without prompts or answers.',
                ),
                const SizedBox(height: 18),
                TextField(
                  enabled: !busy,
                  controller: input,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: 'Report JSON',
                    border: const OutlineInputBorder(),
                    errorMaxLines: 4,
                    errorText: error,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: busy ? null : add,
                      icon: const Icon(Icons.add),
                      label: const Text('Import'),
                    ),
                    if (history.isNotEmpty)
                      TextButton(
                        onPressed: busy ? null : confirmClear,
                        child: const Text('Clear history'),
                      ),
                  ],
                ),
                if (stats != null) ...[
                  const Divider(height: 40),
                  Text('Runs by date', style: typography.titleLarge),
                  for (final (i, run) in history.indexed)
                    Builder(
                      builder: (context) {
                        final all = entries(run);
                        final rate =
                            all.where((r) => r['pass'] == true).length /
                            all.length;
                        return ListTile(
                          selected: i == current,
                          onTap: () => setState(() => current = i),
                          title: Text(
                            '${run['version']}  ·  ${run['time']}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: LinearProgressIndicator(
                            value: rate,
                            color: Colors.orangeAccent,
                          ),
                          trailing: Text('${(100 * rate).toStringAsFixed(1)}%'),
                        );
                      },
                    ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final (label, value) in [
                        ('Passed', "${stats['passed']} / ${rows.length}"),
                        ('Errors', "${stats['errors']}"),
                        (
                          'Always passed',
                          "${(100 * stats['allPass']).toStringAsFixed(1)}%",
                        ),
                        (
                          'Passed once or more',
                          "${(100 * stats['anyPass']).toStringAsFixed(1)}%",
                        ),
                      ])
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(label),
                                Text(value, style: typography.headlineSmall),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (current > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        delta == null
                            ? 'Different suites or repeats'
                            : "Compared with previous run · ${delta['regressions'].length} regressions · ${delta['improvements'].length} improvements",
                      ),
                    ),
                  SwitchListTile(
                    title: const Text('Failures only'),
                    value: failures,
                    onChanged: (v) => setState(() => failures = v),
                  ),
                  for (final item in scores.entries)
                    if (!failures || item.value < 1)
                      ListTile(
                        leading: Icon(
                          item.value == 1
                              ? Icons.check_circle_outline
                              : Icons.error_outline,
                          color: item.value == 1
                              ? Colors.tealAccent
                              : Colors.orangeAccent,
                        ),
                        title: Text(item.key),
                        subtitle:
                            delta?['regressions'].contains(item.key) == true
                            ? const Text('Regression')
                            : null,
                        trailing: Text(
                          '${(100 * item.value).toStringAsFixed(1)}%',
                        ),
                      ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
