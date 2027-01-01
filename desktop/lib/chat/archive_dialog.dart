import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/core.dart';

class ArchiveDialog extends StatefulWidget {
  final String home, name;
  final bool restore;
  const ArchiveDialog({
    super.key,
    required this.home,
    required this.name,
    required this.restore,
  });
  @override
  State<ArchiveDialog> createState() => _ArchiveDialogState();
}

class _ArchiveDialogState extends State<ArchiveDialog> {
  final folder = TextEditingController();
  late final name = TextEditingController(
    text: widget.restore ? '' : widget.name,
  );
  SessionArchive? pending;
  String? status;

  @override
  void dispose() {
    folder.dispose();
    name.dispose();
    super.dispose();
  }

  void clearPreview() {
    setState(() {
      pending = null;
      status = null;
    });
  }

  void submit() {
    try {
      final target = Session(name.text.trim(), widget.home);
      if (folder.text.trim().isEmpty) throw FormatException('Ordner fehlt.');
      final dir = Directory(folder.text.trim());
      if (!widget.restore) {
        final result = SessionArchive.export(target, dir);
        setState(() => status = 'Gesichert in ${result.path}');
      } else if (pending == null) {
        final archive = SessionArchive.read(dir);
        final conflict = target.occupied;
        setState(() {
          status = conflict
              ? 'Name bereits belegt.'
              : '${archive.count} Nachrichten für ${target.name}';
          if (!conflict) pending = archive;
        });
      } else {
        pending!.restore(target);
        Navigator.pop(context, target.name);
      }
    } catch (e) {
      setState(() {
        pending = null;
        status = e is FileSystemException
            ? 'Ordner oder Datei nicht verfügbar.'
            : clean(e.toString());
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.restore ? 'Sicherung einlesen' : 'Sitzung sichern'),
    content: SingleChildScrollView(
      child: SizedBox(
        width: 430,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.restore
                  ? 'Nur vertrauenswürdige Sicherungen öffnen. Vorhandene Sitzungen bleiben erhalten.'
                  : 'Die Sicherung enthält alle Nachrichten im Klartext. Wähle einen privaten Ordner.',
            ),
            TextField(
              controller: name,
              onChanged: (_) => clearPreview(),
              decoration: InputDecoration(
                labelText: widget.restore
                    ? 'Neuer Sitzungsname'
                    : 'Sitzungsname',
              ),
            ),
            TextField(
              controller: folder,
              onChanged: (_) => clearPreview(),
              decoration: InputDecoration(
                labelText: widget.restore
                    ? 'Ordner mit session.json'
                    : 'Zielordner',
              ),
            ),
            if (Platform.isMacOS)
              TextButton(
                onPressed: () async {
                  final path = await const MethodChannel('dai/folder')
                      .invokeMethod<String>('pick');
                  if (mounted && path != null) {
                    folder.text = path;
                    clearPreview();
                  }
                },
                child: const Text('Ordner auswählen'),
              ),
            if (status != null) SelectableText(status!),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Schließen'),
      ),
      FilledButton(
        onPressed: submit,
        child: Text(
          !widget.restore
              ? 'Sichern'
              : pending == null
              ? 'Vorschau'
              : 'Wiederherstellen',
        ),
      ),
    ],
  );
}
