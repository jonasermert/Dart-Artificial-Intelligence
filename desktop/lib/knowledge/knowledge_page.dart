import 'dart:io';
import 'dart:isolate';

import 'package:material_ui/material_ui.dart';

import '../planning/agenda.dart';
import 'changes.dart';
import '../planning/capture.dart';
import '../planning/journal.dart';
import '../planning/planner.dart';
import '../core/core.dart';
import 'knowledge.dart';
import 'links.dart';
import 'repair.dart';
import '../workflows/workflow.dart';
import 'word_triples.dart';

Future<Evidence> _preview(String path, String query) =>
    Isolate.run(() => SourceBook.open(path).preview(query));

Future<String> _brief(String path, String query) =>
    Isolate.run(() => SourceBook.open(path).brief(query));

Future<List<AgendaItem>> _agenda(String path) =>
    Isolate.run(() => Agenda.open(path).plan);

Future<String> _schedule(String path) =>
    Isolate.run(() => TimePlan.open(path, '$path/windows.json').markdown());

Future<String> _handoff(String path) =>
    Isolate.run(() => Journal.open(path).handoff());

Future<String> _reviewPrivacy(String path) =>
    Isolate.run(() => reviewPrivacy(path));

Future<String> _auditLinks(String path) => Isolate.run(() {
  final index = LinkIndex.open(path);
  final issues = index.issues;
  return [
    'Local links: ${index.links.length} · Broken: ${issues.length}',
    for (final row in issues.take(100))
      "${row['file']} · line ${row['line']} · ${row['reason']}",
    if (issues.length > 100) 'Showing the first 100 findings.',
  ].join('\n');
});

Future<String> _suggestLinks(String path) => Isolate.run(() {
  final index = LinkIndex.open(path);
  final issues = index.broken;
  if (issues.isEmpty) return 'No broken local links found.';
  return [
    'Possible destinations · Check each suggestion before use.',
    for (final row in issues.take(10))
      "#${row['id']} · ${row['file']} · line ${row['line']} · column ${row['column']}\n${index.options(row).take(3).join('  ·  ')}",
    if (issues.length > 10)
      'Showing the first 10 issues. Use dai repair list for all locations.',
    'Use dai repair review in the CLI to prepare a separate copy.',
  ].join('\n\n');
});

Future<String> _overlap(String path, int minimum) =>
    Isolate.run(() => overlapSummary(SourceBook.open(path).overlap(minimum)));

Future<String> _compare(String before, String after) =>
    Isolate.run(() => Comparison.open(before, after).markdown());

class KnowledgePage extends StatefulWidget {
  const KnowledgePage({super.key, required this.model});
  final String model;
  @override
  State<KnowledgePage> createState() => _KnowledgePageState();
}

class _KnowledgePageState extends State<KnowledgePage> {
  final baseline = TextEditingController();
  final overlapThreshold = TextEditingController(text: '70');
  int? get minimumOverlap => parseOverlapThreshold(overlapThreshold.text);
  int _reportGeneration = 0;
  final folder = TextEditingController(), question = TextEditingController();
  List<AgendaItem>? tasks;
  Evidence? selected;
  RunControl? active;
  String message = '';
  bool busy = false;
  @override
  void dispose() {
    active?.cancel();
    baseline.dispose();
    overlapThreshold.dispose();
    folder.dispose();
    question.dispose();
    super.dispose();
  }

  void clear(String _) => setState(() {
    _reportGeneration++;
    tasks = null;
    selected = null;
    message = '';
  });
  Future<void> preview() async {
    setState(() {
      busy = true;
      tasks = null;
      selected = null;
      message = '';
    });
    try {
      final data = await _preview(folder.text.trim(), question.text);
      if (mounted)
        setState(() {
          selected = data;
          if (data.passages.isEmpty) message = 'No matching passages.';
        });
    } catch (_) {
      if (mounted)
        setState(
          () => message = 'Check the directory, sources.json and question.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> brief() async {
    setState(() {
      busy = true;
      tasks = null;
      selected = null;
      message = '';
    });
    try {
      final result = await _brief(folder.text.trim(), question.text);
      if (mounted) setState(() => message = result);
    } catch (_) {
      if (mounted)
        setState(
          () => message = 'Check the directory, sources.json and question.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> showTasks() async {
    setState(() {
      busy = true;
      tasks = null;
      selected = null;
      message = '';
    });
    try {
      final result = await _agenda(folder.text.trim());
      if (mounted)
        setState(() {
          tasks = result;
          message = result.isEmpty
              ? 'No open tasks.'
              : 'Open tasks (${result.length})';
        });
    } catch (_) {
      if (mounted)
        setState(
          () => message =
              'Check sources.json, task limits, priorities and dates.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> showSchedule() => showReport(
    _schedule,
    'Check sources.json, windows.json and task estimates.',
  );
  Future<void> showPrivacy() =>
      showReport(_reviewPrivacy, 'Check sources.json and the journal entries.');
  Future<void> showChanges() {
    final before = baseline.text.trim();
    return showReport(
      (after) => _compare(before, after),
      'Check both source directories, manifests and line limits.',
    );
  }

  Future<void> showOverlap() async {
    final minimum = minimumOverlap;
    if (busy || minimum == null || folder.text.trim().isEmpty) return;
    await showReport(
      (path) => _overlap(path, minimum),
      'Check the source manifest and the 250,000 word limit.',
    );
  }

  Future<void> showHandoff() => showReport(
    _handoff,
    'Check sources.json and the journal headings, dates and actions.',
  );
  Future<void> showReport(
    Future<String> Function(String) load,
    String error,
  ) async {
    if (busy) return;
    final generation = ++_reportGeneration;
    setState(() {
      busy = true;
      tasks = null;
      selected = null;
      message = '';
    });
    try {
      final report = await load(folder.text.trim());
      if (mounted && generation == _reportGeneration) {
        setState(() => message = report);
      }
    } catch (_) {
      if (mounted && generation == _reportGeneration) {
        setState(() => message = error);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> send() async {
    final data = selected!;
    late Uri origin;
    try {
      origin = ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']);
    } catch (_) {
      setState(() => message = 'Invalid Ollama address.');
      return;
    }
    final allowed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Send selected evidence?'),
        content: Text(
          'Ollama  $origin\nModel  ${widget.model}\nSend the question and all ${data.passages.length} displayed passages including filenames and hashes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send to Ollama'),
          ),
        ],
      ),
    );
    if (!mounted || allowed != true) return;
    final token = RunControl();
    setState(() {
      active = token;
      busy = true;
      message = 'Checking sources…';
    });
    try {
      final current = await _preview(folder.text.trim(), question.text);
      if (!mounted || token.cancelled) return;
      if (data.digest != current.digest) {
        setState(() {
          selected = null;
          message = 'Sources changed. Preview again.';
        });
        return;
      }
      setState(() => message = 'Waiting for the model…');
      final result = await current.ask(
        data.digest,
        origin: origin,
        model: widget.model,
        control: token,
      );
      final ref = result['citation'];
      if (mounted)
        setState(
          () => message = clean(
            "${result['answer']}\n\n${ref['file']} · line ${ref['line']}\n“${ref['quote']}”\n\nCheck that the quote supports the answer.",
          ),
        );
    } catch (_) {
      if (mounted)
        setState(
          () => message =
              'No verified quote available. Check the sources and model.',
        );
    } finally {
      if (mounted)
        setState(() {
          if (token.cancelled) message = 'Cancelled.';
          active = null;
          busy = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Knowledge')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        TextField(
          controller: folder,
          onChanged: clear,
          enabled: !busy,
          decoration: const InputDecoration(
            labelText: 'Directory containing sources.json',
          ),
        ),
        TextField(
          controller: baseline,
          enabled: !busy,
          onChanged: clear,
          decoration: const InputDecoration(
            labelText: 'Earlier directory for comparison (optional)',
          ),
        ),
        TextField(
          key: const Key('knowledge-question'),
          controller: question,
          onChanged: clear,
          enabled: !busy,
          decoration: const InputDecoration(labelText: 'Question'),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          children: [
            OutlinedButton(
              onPressed: busy ? null : preview,
              child: const Text('Preview offline'),
            ),
            OutlinedButton(
              onPressed: busy ? null : brief,
              child: const Text('Offline brief'),
            ),
            OutlinedButton(
              onPressed: busy ? null : showTasks,
              child: const Text('Open agenda'),
            ),
            OutlinedButton(
              onPressed: busy ? null : showSchedule,
              child: const Text('Time plan'),
            ),
            OutlinedButton(
              onPressed: busy ? null : showHandoff,
              child: const Text('Session handoff'),
            ),
            OutlinedButton(
              onPressed: busy ? null : showPrivacy,
              child: const Text('Privacy review'),
            ),
            OutlinedButton(
              onPressed:
                  busy ||
                      baseline.text.trim().isEmpty ||
                      folder.text.trim().isEmpty
                  ? null
                  : showChanges,
              child: const Text('Compare offline'),
            ),
            OutlinedButton(
              onPressed: busy || folder.text.trim().isEmpty
                  ? null
                  : () => showReport(
                      _auditLinks,
                      'Check the source manifest, link encoding and size limits.',
                    ),
              child: const Text('Audit links'),
            ),
            OutlinedButton(
              onPressed: busy || folder.text.trim().isEmpty
                  ? null
                  : () => showReport(
                      _suggestLinks,
                      'Check the source directory and link encoding.',
                    ),
              child: const Text('Suggest link fixes'),
            ),
            SizedBox(
              width: 200,
              child: TextField(
                key: const Key('overlap-threshold'),
                controller: overlapThreshold,
                onChanged: clear,
                enabled: !busy,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: 'Overlap threshold (%)',
                  isDense: true,
                  errorText: minimumOverlap == null
                      ? 'Enter a whole number from 1 to 100.'
                      : null,
                ),
              ),
            ),
            OutlinedButton(
              onPressed:
                  busy || folder.text.trim().isEmpty || minimumOverlap == null
                  ? null
                  : showOverlap,
              child: const Text('Find similar documents'),
            ),
            if (active != null)
              TextButton(
                onPressed: () => active?.cancel(),
                child: const Text('Cancel'),
              )
            else
              FilledButton(
                onPressed:
                    busy || selected == null || selected!.passages.isEmpty
                    ? null
                    : send,
                child: const Text('Review and ask'),
              ),
          ],
        ),
        if (busy) const LinearProgressIndicator(),
        if (message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: SelectableText(message),
          ),
        if (tasks case final List<AgendaItem> items)
          for (final item in items)
            Card(
              child: ListTile(
                title: SelectableText(clean(item.text)),
                subtitle: Text(
                  '${item.priority} · ${item.file} · line ${item.line}',
                ),
              ),
            ),
        if (selected case final Evidence data)
          for (final hit in data.passages)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      "${hit['file']} · line ${hit['line']}",
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText(clean(hit['text'])),
                  ],
                ),
              ),
            ),
      ],
    ),
  );
}
