part of 'core.dart';

typedef _Snapshot = ({
  String text,
  DateTime modified,
  DateTime changed,
  int mode,
});
typedef _Undo = ({String path, String? original, _Snapshot saved});

const _stale = 'File changed. Read it again before proposing an edit.';

_Snapshot? _snapshot(File file) {
  final type = FileSystemEntity.typeSync(file.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return null;
  if (type != FileSystemEntityType.file) throw const _EditError('Gesperrt.');
  final stat = file.statSync();
  if (stat.size > 32000) throw const _EditError('Datei zu groß.');
  final bytes = file.readAsBytesSync();
  if (bytes.length > 32000) throw const _EditError('Datei zu groß.');
  if (bytes.contains(0)) throw const _EditError('Binärdatei gesperrt.');
  // Prefix a byte to preserve any UTF-8 BOM during a round trip.
  return (
    text: utf8.decode([32, ...bytes]).substring(1),
    modified: stat.modified,
    changed: stat.changed,
    mode: stat.mode,
  );
}

class _EditError implements Exception {
  final String message;
  const _EditError(this.message);
}

String _review(String path, String? before, String? after) {
  final action = after == null
      ? 'Delete'
      : before == null
      ? 'Create'
      : 'Replace';
  final out = StringBuffer()..writeln('$action ${jsonEncode(path)}');
  void lines(String prefix, String text) {
    for (final line in text.split('\n')) {
      out.writeln('$prefix ${jsonEncode(line)}');
    }
  }

  if (before != null) lines('-', before);
  if (after != null) lines('+', after);
  return clean(out.toString());
}

extension EditReview on Agent {
  bool get canUndo => writable && _undo != null;
  void forgetEdits() {
    _undo = null;
    _seen.clear();
  }

  Future<String> undoLastEdit() async {
    final undo = _undo;
    if (!canUndo || undo == null) return 'No edit to undo.';
    try {
      return await _apply(undo.path, undo.saved, undo.original, undoing: true);
    } on _EditError catch (e) {
      return e.message;
    } on FileSystemException {
      return 'Unable to restore the file.';
    } on FormatException {
      return _stale;
    }
  }

  Future<String> _apply(
    String path,
    _Snapshot? expected,
    String? next, {
    bool undoing = false,
  }) async {
    if (!writable || _reviewing) return 'Gesperrt.';
    final full = resolve(path);
    if (full == null) return 'Gesperrt.';
    final file = File(full);
    bool unchanged() => resolve(path) == full && _snapshot(file) == expected;
    if (!unchanged()) return _stale;
    if (expected?.text == next) return 'No changes.';
    _reviewing = true;
    Directory? temp;
    try {
      if (!await confirm(_review(full, expected?.text, next)))
        return 'Abgelehnt.';
      if (!unchanged()) return _stale;
      if (next == null) {
        file.deleteSync();
      } else {
        temp = file.parent.createTempSync('.dai-');
        final staged = File('${temp.path}/new');
        if (expected != null) file.copySync(staged.path);
        staged.writeAsStringSync(next, flush: true);
        // Keep the final comparison and same-directory rename synchronous.
        if (!unchanged()) return _stale;
        staged.renameSync(full);
      }
      final saved = _snapshot(file);
      if (saved?.text != next) return _stale;
      _seen[path] = saved;
      _undo = undoing || saved == null
          ? null
          : (path: path, original: expected?.text, saved: saved);
      return undoing ? 'Edit undone.' : 'Gespeichert.';
    } finally {
      _reviewing = false;
      temp?.deleteSync(recursive: true);
    }
  }
}
