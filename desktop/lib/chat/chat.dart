import '../prompts/prompt_page.dart';
import '../knowledge/knowledge_page.dart';
import '../workflows/workflow_page.dart';
import "../github/projects.dart";
import 'chat_profile.dart';
import 'session_picker.dart';
import 'archive_dialog.dart';

import 'package:flutter/services.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/core.dart';

class Chat extends StatefulWidget {
  final String? home;
  const Chat({super.key, this.home});
  @override
  State<Chat> createState() => _ChatState();
}

class _ChatState extends State<Chat> {
  final profileInput = TextEditingController(),
      input = TextEditingController(),
      model = TextEditingController(text: 'qwen3:4b'),
      folder = TextEditingController(),
      session = TextEditingController();
  final scroll = ScrollController();
  Agent? agent;
  String live = '', provider = 'ollama';
  bool rag = false, dashboard = true;
  final events = <String>[];
  void activity(String name) {
    if (!mounted) return;
    setState(() {
      events.insert(0, '${DateTime.now().toString().substring(11, 19)}  $name');
      if (events.length > 50) events.removeLast();
    });
  }

  bool write = false, team = false, busy = false;
  String? error, pending;
  @override
  void dispose() {
    for (final c in [profileInput, input, model, folder, session, scroll]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<bool> confirmAction(String action) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Aktion prüfen'),
            content: SingleChildScrollView(child: SelectableText(action)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Ablehnen'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Erlauben'),
              ),
            ],
          ),
        ) ??
        false;
  }

  ChatProfile? profile;
  bool streaming = true, loading = false;
  bool get restricted => profile?.readOnly ?? false;

  Future<void> importProfile() async {
    final raw = profileInput.text.trim();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = raw.startsWith('{')
          ? ChatProfile.parse(raw)
          : await ChatProfile.load(raw);
      if (!mounted || agent != null) return;
      setState(() {
        profile = next;
        if (provider == 'ollama' && next.model != null)
          model.text = next.model!;
        team = next.team;
        streaming = next.stream;
        if (restricted) {
          session.clear();
          write = false;
        }
        profileInput.clear();
      });
    } catch (_) {
      if (mounted)
        setState(
          () => error =
              'Profil konnte nicht geladen werden. JSON und Pfad prüfen.',
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  int turns = 8;
  Widget turnSelector(
    int value,
    ValueChanged<int> update,
  ) => DropdownButtonFormField<int>(
    initialValue: value,
    decoration: const InputDecoration(labelText: 'Bisherige Gesprächsrunden'),
    items: [
      for (int i = 0; i <= 8; i++)
        DropdownMenuItem(value: i, child: Text(i == 0 ? 'Ohne Verlauf' : '$i')),
    ],
    onChanged: (v) {
      if (v != null) update(v);
    },
  );

  Future<void> chooseContext(Agent a) async {
    var count = a.contextTurns;
    final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final selected = a.selectContext(count);
          return AlertDialog(
            title: const Text('Kontext prüfen'),
            content: SizedBox(
              width: 480,
              height: 350,
              child: Column(
                children: [
                  turnSelector(count, (v) => refresh(() => count = v)),
                  if (selected.isEmpty)
                    const Text('Keine früheren Nachrichten.'),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final row in selected)
                          ListTile(
                            title: Text(row['role'] == 'user' ? 'Du' : 'dai'),
                            subtitle: SelectableText(
                              clean(row['content'] as String),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, count),
                child: const Text('Übernehmen'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && chosen != null)
      setState(() => a.contextTurns = turns = chosen);
  }

  Agent configured(String? path) =>
      Agent(
          path,
          model.text.trim(),
          write && !restricted,
          confirm: confirmAction,
        )
        ..contextTurns = turns
        ..provider = provider
        ..team = team
        ..knowledge = rag ? path : null
        ..processes = !restricted && !Platform.isMacOS;

  Widget preview() {
    final a = configured(
      folder.text.trim().isEmpty ? null : folder.text.trim(),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Werkzeuge vor dem Start',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              a.tools.map((t) => t['function']['name']).join(' · '),
              key: const Key('tool-preview'),
            ),
            Text(
              [
                provider,
                a.model,
                if (restricted) 'Nur lesen',
                if (team) 'Team',
                if (streaming) 'Streaming',
                if (rag) 'Textsuche',
                if (!restricted && session.text.trim().isNotEmpty) 'Sitzung',
              ].join(' · '),
            ),
            if (provider != 'ollama')
              const Text(
                'Dateiinhalte können an den Cloud-Anbieter gesendet werden.',
              ),
          ],
        ),
      ),
    );
  }

  void start() {
    if (loading) return;
    try {
      final path = folder.text.trim();
      if (path.isNotEmpty && !Directory(path).existsSync())
        throw FormatException('Ordner fehlt.');
      if (model.text.trim().isEmpty) throw FormatException('Modell angeben.');
      if (rag && path.isEmpty)
        throw FormatException('Wissensordner auswählen.');
      final a = configured(
        path.isEmpty ? null : Directory(path).resolveSymbolicLinksSync(),
      );
      events.clear();
      a.onEvent = activity;
      if (streaming)
        a.onToken = (token) {
          if (mounted) {
            setState(() => live += token);
            bottom();
          }
        };
      if (!restricted && session.text.trim().isNotEmpty) {
        final storage = Session(
          session.text.trim(),
          widget.home ?? Platform.environment['HOME']!,
        );
        a.session = storage;
        a.history.addAll(storage.load());
      }
      setState(() {
        agent = a;
        error = null;
      });
      bottom();
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  void bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
  });
  Future<void> send() async {
    final text = input.text.trim();
    if (busy || text.isEmpty) return;
    setState(() {
      busy = true;
      live = '';
      pending = text;
      error = null;
      input.clear();
    });
    bottom();
    try {
      await agent!.run(text);
    } catch (e) {
      if (mounted) {
        error = e is SocketException
            ? '$provider ist nicht erreichbar.'
            : e.toString();
        input.text = text;
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          live = '';
          pending = null;
        });
        bottom();
      }
    }
  }

  Widget field(String label, TextEditingController c) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextField(
      controller: c,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    ),
  );
  Widget setup() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 510),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Neuer Chat',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                'Ohne Sitzungsnamen bleibt der Verlauf im Arbeitsspeicher.',
              ),
            ),
            field('Profil · JSON oder Dateipfad', profileInput),
            Wrap(
              children: [
                OutlinedButton(
                  onPressed: loading ? null : importProfile,
                  child: const Text('Profil laden'),
                ),
                if (profile != null)
                  TextButton(
                    onPressed: loading
                        ? null
                        : () => setState(() {
                            profile = null;
                            streaming = true;
                            team = false;
                            error = null;
                            if (provider == 'ollama') model.text = 'qwen3:4b';
                          }),
                    child: const Text('Profil entfernen'),
                  ),
              ],
            ),
            DropdownButtonFormField<String>(
              initialValue: provider,
              decoration: const InputDecoration(labelText: 'Anbieter'),
              items: [
                for (final p in ['ollama', ...providers.keys])
                  DropdownMenuItem(value: p, child: Text(p)),
              ],
              onChanged: (v) => setState(() {
                provider = v!;
                model.text = v == 'ollama'
                    ? (profile?.model ?? 'qwen3:4b')
                    : '';
              }),
            ),
            const SizedBox(height: 12),
            field('Modell', model),
            turnSelector(turns, (v) => setState(() => turns = v)),
            SwitchListTile(
              title: const Text('Textstellen im Ordner suchen'),
              value: rag,
              onChanged: (v) => setState(() => rag = v),
            ),
            if (!restricted) ...[
              field('Sitzung öffnen oder anlegen (optional)', session),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (final restore in [false, true])
                    TextButton(
                      onPressed: loading
                          ? null
                          : () async {
                              final selected = await showDialog<String>(
                                context: context,
                                builder: (_) => ArchiveDialog(
                                  home:
                                      widget.home ??
                                      Platform.environment['HOME']!,
                                  name: session.text.trim(),
                                  restore: restore,
                                ),
                              );
                              if (mounted && !restricted && selected != null)
                                setState(() => session.text = selected);
                            },
                      child: Text(
                        restore ? 'Sicherung einlesen' : 'Sitzung sichern',
                      ),
                    ),
                ],
              ),
              TextButton.icon(
                icon: const Icon(Icons.history),
                label: const Text('Sitzungen durchsuchen'),
                onPressed: loading
                    ? null
                    : () async {
                        final chosen = await showDialog<String>(
                          context: context,
                          builder: (_) => SessionPicker(
                            store: Store(
                              widget.home ?? Platform.environment['HOME']!,
                            ),
                          ),
                        );
                        if (mounted && !restricted && chosen != null)
                          setState(() => session.text = chosen);
                      },
              ),
            ],
            if (Platform.isMacOS)
              TextButton(
                onPressed: () async {
                  final chosen = await const MethodChannel('dai/folder')
                      .invokeMethod<String>('pick');
                  if (mounted && chosen != null)
                    setState(() => folder.text = chosen);
                },
                child: const Text('Ordner auswählen'),
              ),
            field('Ordner zum Lesen · absoluter Pfad (optional)', folder),
            SwitchListTile(
              title: const Text('Schreibvorschläge erlauben'),
              value: write,
              onChanged: restricted ? null : (v) => setState(() => write = v),
            ),
            SwitchListTile(
              title: const Text('Planung und Gegenprüfung'),
              value: team,
              onChanged: (v) => setState(() => team = v),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              title: const Text('Streaming'),
              value: streaming,
              onChanged: (v) => setState(() => streaming = v),
            ),
            preview(),
            FilledButton(
              onPressed: loading ? null : start,
              child: const Text('Chat öffnen'),
            ),
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final a = agent;
    return Scaffold(
      appBar: AppBar(
        title: Text(a == null ? 'dai   /   Lokal' : 'dai   /   ${a.model}'),
        actions: [
          if (a == null)
            IconButton(
              tooltip: 'Prompt templates',
              icon: const Icon(Icons.edit_note),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const PromptPage())),
            ),
          if (a == null)
            IconButton(
              tooltip: 'Knowledge',
              icon: const Icon(Icons.library_books_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => KnowledgePage(
                    model: model.text.trim().isEmpty
                        ? 'qwen3:4b'
                        : model.text.trim(),
                  ),
                ),
              ),
            ),
          if (a == null)
            IconButton(
              tooltip: 'Workflows',
              icon: const Icon(Icons.account_tree_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => WorkflowPage(
                    model: model.text.trim().isEmpty
                        ? 'qwen3:4b'
                        : model.text.trim(),
                  ),
                ),
              ),
            ),
          if (a == null)
            TextButton.icon(
              onPressed: () async {
                final text = await Navigator.of(context).push<String>(
                  MaterialPageRoute(builder: (_) => const Projects()),
                );
                if (mounted && text != null) {
                  input.text = text;
                  start();
                }
              },
              icon: const Icon(Icons.folder_open_outlined),
              label: const Text("GitHub"),
            ),
          if (a != null)
            IconButton(
              tooltip: 'Kontext prüfen',
              icon: const Icon(Icons.chat_outlined),
              onPressed: busy ? null : () => chooseContext(a),
            ),
          if (a != null && a.canUndo)
            IconButton(
              tooltip: 'Letzte Änderung rückgängig machen',
              icon: const Icon(Icons.undo),
              onPressed: busy
                  ? null
                  : () async {
                      setState(() => busy = true);
                      try {
                        final result = await a.undoLastEdit();
                        if (mounted) {
                          activity(result);
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text(result)));
                        }
                      } finally {
                        if (mounted) setState(() => busy = false);
                      }
                    },
            ),
          if (a != null)
            IconButton(
              tooltip: 'Aktivität',
              onPressed: () => setState(() => dashboard = !dashboard),
              icon: const Icon(Icons.monitor_heart_outlined),
            ),
          if (a != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      setState(() {
                        agent = null;
                        error = null;
                        input.clear();
                      });
                    },
              child: const Text('Chat wechseln'),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (error != null)
              LimitedBox(
                maxHeight: 90,
                child: SingleChildScrollView(
                  child: SelectableText(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            if (a == null)
              Expanded(child: setup())
            else ...[
              Text(
                a.root ?? 'Ohne Dateizugriff',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (dashboard)
                Container(
                  margin: const EdgeInsets.fromLTRB(18, 10, 18, 0),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xff19242b),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.circle,
                            size: 10,
                            color: busy ? Colors.amber : Colors.tealAccent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${busy ? "Aktiv" : "Bereit"}  ·  $provider  ·  ${a.tools.length} Werkzeuge',
                            ),
                          ),
                          Text(team ? "Team" : "Einzelmodus"),
                        ],
                      ),
                      if (events.isNotEmpty)
                        SizedBox(
                          height: 70,
                          child: ListView(
                            children: [
                              for (final event in events)
                                Text(
                                  event,
                                  style: const TextStyle(fontSize: 13),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: a.history.isEmpty && pending == null
                    ? const Center(
                        child: Text(
                          'Wobei kann ich dir helfen?',
                          style: TextStyle(fontSize: 24),
                        ),
                      )
                    : ListView(
                        controller: scroll,
                        padding: const EdgeInsets.all(24),
                        children: [
                          for (final m in [
                            ...a.history,
                            if (pending != null)
                              {'role': 'user', 'content': pending},
                            if (live.isNotEmpty)
                              {'role': 'assistant', 'content': live},
                          ])
                            Card(
                              color: m['role'] == 'user'
                                  ? const Color(0xff1a3636)
                                  : const Color(0xff1d242e),
                              child: Padding(
                                padding: const EdgeInsets.all(18),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      m['role'] == 'user' ? 'DU' : 'DAI',
                                      style: const TextStyle(
                                        color: Color(0xff82ddc9),
                                        letterSpacing: 2,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    SelectableText(m['content'] as String),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              if (busy) const LinearProgressIndicator(),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        autofocus: true,
                        enabled: !busy,
                        onSubmitted: (_) => send(),
                        decoration: const InputDecoration(
                          hintText: 'Nachricht eingeben',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    IconButton.filled(
                      onPressed: busy ? null : send,
                      icon: const Icon(Icons.arrow_upward),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
