import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/core.dart';
import 'prompt_batch.dart';
import 'prompt_template.dart';

class PromptPage extends StatefulWidget {
  const PromptPage({super.key});
  @override
  State<PromptPage> createState() => _PromptPageState();
}

class _PromptPageState extends State<PromptPage> {
  final body = TextEditingController(
    text: 'Explain {{topic}} to {{audience}}.',
  );
  final values = <String, String>{};
  PromptTemplate? prompt;
  String? result, error;

  @override
  void dispose() {
    body.dispose();
    super.dispose();
  }

  void reset() {
    prompt = null;
    values.clear();
    error = result = null;
  }

  void prepare() => setState(() {
    reset();
    try {
      prompt = PromptTemplate.parse({
        'schema': 1,
        'name': 'draft',
        'template': body.text,
      });
    } on FormatException {
      error = 'Add 1–16 fields such as {{topic}} using lowercase names.';
    }
  });

  void render({bool workflow = false}) => setState(() {
    error = result = null;
    try {
      final task = prompt!.render(values);
      result = workflow ? jsonEncode(promptFlow(task)) : clean(task);
    } on FormatException {
      error = 'Fill every field and check the size limits.';
    }
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Prompt templates')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Work offline. Edit the template, build its fields and select the result to copy it.',
          ),
          TextField(
            controller: body,
            minLines: 2,
            maxLines: 6,
            decoration: const InputDecoration(labelText: 'Template'),
            onChanged: (_) => setState(reset),
          ),
          OutlinedButton(onPressed: prepare, child: const Text('Build fields')),
          if (prompt case final PromptTemplate current) ...[
            for (final name in current.fields)
              TextField(
                key: ValueKey((current, name)),
                decoration: InputDecoration(labelText: name),
                maxLines: 3,
                minLines: 1,
                onChanged: (value) => setState(() {
                  values[name] = value;
                  error = result = null;
                }),
              ),
            Wrap(
              spacing: 12,
              children: [
                OutlinedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => BatchPreviewPage(template: current),
                    ),
                  ),
                  child: const Text('Preview batch'),
                ),
                FilledButton(
                  onPressed: () => render(),
                  child: const Text('Render offline'),
                ),
                OutlinedButton(
                  onPressed: () => render(workflow: true),
                  child: const Text('Workflow JSON'),
                ),
              ],
            ),
          ],
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (result != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: SelectableText(result!),
            ),
        ],
      ),
    ),
  );
}

class BatchPreviewPage extends StatefulWidget {
  const BatchPreviewPage({super.key, required this.template});
  final PromptTemplate template;
  @override
  State<BatchPreviewPage> createState() => _BatchPreviewPageState();
}

class _BatchPreviewPageState extends State<BatchPreviewPage> {
  final input = TextEditingController();
  PromptBatch? batch;
  String? error;

  @override
  void initState() {
    super.initState();
    input.text = const JsonEncoder.withIndent('  ').convert({
      'schema': 1,
      'rows': [
        {
          'id': 'example',
          'values': {for (final field in widget.template.fields) field: ''},
        },
      ],
    });
  }

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void inspect() => setState(() {
    batch = null;
    error = null;
    try {
      if (utf8.encode(input.text).length > 262144) throw FormatException();
      final data = jsonDecode(input.text);
      if (data is! Json) throw FormatException();
      batch = PromptBatch.parse(widget.template, data);
    } on FormatException {
      error = 'Check the JSON, unique IDs and required fields. Use 1–20 rows and up to 256 KiB.';
    }
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Offline batch preview')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Fill the sample or paste a batch. No model requests are sent.',
        ),
        TextField(
          controller: input,
          minLines: 5,
          maxLines: 10,
          decoration: const InputDecoration(labelText: 'Batch JSON'),
          onChanged: (_) => setState(() {
            batch = null;
            error = null;
          }),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: inspect,
            child: const Text('Check batch'),
          ),
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (batch case final PromptBatch data) ...[
          Text(
            '${data.rows.length} tasks · ${data.duplicates.length} duplicate groups',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final row in data.rows)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SelectableText('${row.id}\n${clean(row.task)}'),
              ),
            ),
        ],
      ],
    ),
  );
}
