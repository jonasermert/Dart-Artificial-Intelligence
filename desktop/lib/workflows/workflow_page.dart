import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/core.dart';
import 'workflow.dart';

class WorkflowPage extends StatefulWidget {
  const WorkflowPage({super.key, required this.model});
  final String model;
  @override
  State<WorkflowPage> createState() => _WorkflowPageState();
}

class _WorkflowPageState extends State<WorkflowPage> {
  final path = TextEditingController(), input = TextEditingController();
  Workflow? flow;
  RunControl? active;
  String status = '';
  String? target;
  int limit = 12;
  final states = <String, String>{};
  void resetRun() {
    target = null;
    states.clear();
    status = '';
  }

  bool get busy => active != null;
  @override
  void dispose() {
    active?.cancel();
    path.dispose();
    input.dispose();
    super.dispose();
  }

  void preview() {
    setState(() {
      flow = null;
      resetRun();
      try {
        flow = Workflow.read(path.text.trim());
      } catch (_) {
        status = 'Cannot read this workflow. Check the path and definition.';
      }
    });
  }

  Future<void> start() async {
    final definition = flow!.select(target);
    if (definition.steps.length > limit) {
      setState(() => status = 'Request limit exceeded.');
      return;
    }
    final needs = definition.steps.any((s) => s.needs.contains('stdin'));
    final text = input.text;
    if (needs && (text.trim().isEmpty || utf8.encode(text).length > 65536)) {
      setState(() => status = 'Enter between 1 and 65536 UTF-8 bytes of text.');
      return;
    }
    late Uri origin;
    try {
      origin = ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']);
    } catch (_) {
      setState(() => status = 'Invalid Ollama server address.');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Send workflow to Ollama?'),
        content: Text(
          'Server  $origin\nModel  ${widget.model}\nTarget  ${target ?? "All steps"}\nRequests  ${definition.steps.length} of $limit\nParallel requests  ${definition.parallelism}\nInput  ${needs ? utf8.encode(text).length : 0} bytes\n\nPrompts, declared inputs and selected results will be sent.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirm run'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    final token = RunControl();
    setState(() {
      states.clear();
      active = token;
      status = 'Running…';
    });
    String result;
    try {
      result = await definition.run(
        origin: origin,
        model: widget.model,
        json: false,
        control: token,
        maxRequests: limit,
        onEvent: (event) {
          if (mounted && active == token)
            setState(() => states[event['step']] = event['state']);
        },
        input: needs ? Stream.value(utf8.encode(text)) : null,
      );
    } catch (_) {
      result = token.cancelled
          ? 'Cancelled.'
          : 'Workflow failed. Check the model and connection.';
    }
    if (mounted)
      setState(() {
        active = null;
        status = result;
      });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Workflows')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        TextField(
          controller: path,
          enabled: !busy,
          decoration: const InputDecoration(labelText: 'Workflow JSON path'),
          onChanged: (_) => setState(() {
            flow = null;
            resetRun();
          }),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: busy ? null : preview,
            child: const Text('Preview steps'),
          ),
        ),
        if (flow case final Workflow current) ...[
          Wrap(
            spacing: 16,
            children: [
              DropdownButton<String>(
                value: target ?? '',
                items: [
                  const DropdownMenuItem(value: '', child: Text('All steps')),
                  for (final s in current.steps)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text('Target  ${s.id}'),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        resetRun();
                        target = value == '' ? null : value;
                      }),
              ),
              DropdownButton<int>(
                value: limit,
                items: [
                  for (var i = 1; i <= 12; i++)
                    DropdownMenuItem(
                      value: i,
                      child: Text('Request limit  $i'),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        limit = value!;
                        states.clear();
                        status = '';
                      }),
              ),
            ],
          ),
          if (current.select(target).steps.length > limit)
            const Text(
              'Request limit exceeded. Select fewer steps or raise the limit.',
            ),
          for (final step in current.select(target).steps)
            Card(
              child: ListTile(
                title: Text(step.id),
                trailing: states.containsKey(step.id)
                    ? Text(states[step.id]!)
                    : null,
                subtitle: Text(
                  'Inputs  ${step.needs.isEmpty ? "none" : step.needs.join(", ")}\n${step.prompt}${step.output == null ? '' : '\nOutput  ${step.output}'}',
                ),
              ),
            ),
          if (current
              .select(target)
              .steps
              .any((s) => s.needs.contains('stdin')))
            TextField(
              controller: input,
              enabled: !busy,
              minLines: 2,
              maxLines: 7,
              decoration: const InputDecoration(labelText: 'Input text'),
              onChanged: (_) => setState(() {
                status = '';
                states.clear();
              }),
            ),
          const SizedBox(height: 12),
          if (busy)
            OutlinedButton(
              onPressed: () => active?.cancel(),
              child: const Text('Cancel run'),
            )
          else
            FilledButton(
              onPressed: current.select(target).steps.length > limit
                  ? null
                  : start,
              child: const Text('Run workflow'),
            ),
        ],
        const SizedBox(height: 16),
        SelectableText(status),
      ],
    ),
  );
}
