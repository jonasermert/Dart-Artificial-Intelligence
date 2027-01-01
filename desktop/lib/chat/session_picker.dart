import 'package:material_ui/material_ui.dart';

import '../core/core.dart';

class SessionPicker extends StatefulWidget {
  final Store store;
  const SessionPicker({super.key, required this.store});
  @override
  State<SessionPicker> createState() => _SessionPickerState();
}

class _SessionPickerState extends State<SessionPicker> {
  List<Json> sessions = [];
  List<Json> messages = [];
  String filter = '';
  String? selected, error;

  @override
  void initState() {
    super.initState();
    try {
      sessions = widget.store.sessions();
    } catch (_) {
      error = 'Sitzungen konnten nicht geladen werden.';
    }
  }

  void preview(String name) {
    setState(() {
      try {
        messages = Session(name, widget.store.home).recent();
        if (messages.isEmpty) throw StateError('Empty session');
        selected = name;
        error = null;
      } catch (_) {
        error = 'Sitzung nicht mehr verfügbar.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible = sessions
        .where((row) => row['name'].toString().toLowerCase().contains(filter))
        .toList();
    return Dialog(
      child: SizedBox(
        width: 560,
        height: 500,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                selected ?? 'Gespeicherte Sitzungen',
                style: Theme.of(context).textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              if (selected == null)
                TextFormField(
                  initialValue: filter,
                  decoration: const InputDecoration(
                    labelText: 'Nach Namen suchen',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (s) =>
                      setState(() => filter = s.trim().toLowerCase()),
                )
              else
                const Text('Vorschau · bis zu 16 Nachrichten · nur lokal'),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Expanded(
                child: selected == null
                    ? visible.isEmpty
                          ? const Center(
                              child: Text('Keine Sitzungen gefunden.'),
                            )
                          : ListView.builder(
                              itemCount: visible.length,
                              itemBuilder: (_, i) {
                                final row = visible[i];
                                return ListTile(
                                  title: Text(row['name'] as String),
                                  subtitle: Text(
                                    "${row['messages']} Nachrichten",
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => preview(row['name'] as String),
                                );
                              },
                            )
                    : ListView.builder(
                        key: ValueKey(selected),
                        itemCount: messages.length,
                        itemBuilder: (_, i) {
                          final row = messages[i];
                          return ListTile(
                            title: Text(row['role'] == 'user' ? 'Du' : 'dai'),
                            subtitle: SelectableText(
                              clean(row['content'] as String),
                            ),
                          );
                        },
                      ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Abbrechen'),
                  ),
                  if (selected != null) ...[
                    TextButton(
                      onPressed: () => setState(() {
                        selected = null;
                        messages = [];
                      }),
                      child: const Text('Zurück'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, selected),
                      child: const Text('Auswählen'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
