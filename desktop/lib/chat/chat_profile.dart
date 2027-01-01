import 'dart:convert';
import 'dart:io';

/// Portable preferences shared by CLI and desktop clients.
/// A profile can narrow access but must never grant a new tool.
final class ChatProfile {
  final String? model;
  final bool readOnly, stream, team;
  const ChatProfile._(this.model, this.readOnly, this.stream, this.team);

  static Future<ChatProfile> load(String path) async {
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw FormatException('Expected a regular profile file.');
    }
    final file = await File(path).open();
    try {
      final bytes = await file.read(16385);
      if (bytes.length > 16384)
        throw FormatException('Profile exceeds 16 KiB.');
      return parse(utf8.decode(bytes));
    } on FormatException {
      throw FormatException(
        'Invalid profile. Check schema 1 and the supported fields.',
      );
    } finally {
      await file.close();
    }
  }

  static ChatProfile parse(String source) {
    if (source.length > 16384 || utf8.encode(source).length > 16384) {
      throw FormatException('Profile exceeds 16 KiB.');
    }
    final data = jsonDecode(source);
    if (data is! Map<String, dynamic> ||
        data['schema'] is! int ||
        data['schema'] != 1 ||
        data.keys.any(
          (key) => !const {
            'schema',
            'model',
            'stream',
            'team',
            'readOnly',
          }.contains(key),
        )) {
      throw FormatException('Unsupported profile schema or field.');
    }
    final model = data['model'];
    if (data.containsKey('model') &&
        (model is! String ||
            !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._:/-]{0,127}$').hasMatch(model))) {
      throw FormatException('Invalid model identifier.');
    }
    bool flag(String key) {
      if (!data.containsKey(key)) return false;
      if (data[key] is! bool) throw FormatException('Expected a boolean.');
      return data[key] as bool;
    }

    return ChatProfile._(
      model as String?,
      flag('readOnly'),
      flag('stream'),
      flag('team'),
    );
  }
}
