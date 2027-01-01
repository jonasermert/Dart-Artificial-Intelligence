import 'dart:convert';
import 'dart:io';

void main() {
  final temp = Directory.systemTemp.createTempSync('dai-notices-');
  try {
    Directory('${temp.path}/docs/legal').createSync(recursive: true);
    for (final name in ['LICENSE', 'NOTICE', 'docs/legal/THIRD_PARTY_LICENSES.md']) {
      File(name).copySync('${temp.path}/$name');
    }
    Directory('${temp.path}/.dart_tool').createSync();
    Directory('${temp.path}/dependency').createSync();
    File('${temp.path}/.dart_tool/package_config.json').writeAsStringSync(
      jsonEncode({
        'configVersion': 2,
        'packages': [
          {'name': 'dai_cli', 'rootUri': '../'},
          {'name': 'example', 'rootUri': '../dependency'},
        ],
      }),
    );
    ProcessResult collect() => Process.runSync(Platform.resolvedExecutable, [
      File('tool/packaging/notices.dart').absolute.path,
      'out',
    ], workingDirectory: temp.path);
    if (collect().exitCode == 0) throw StateError('Missing license accepted');
    File('${temp.path}/dependency/LICENSE').writeAsStringSync('terms');
    File('${temp.path}/dependency/NOTICE').writeAsStringSync('credit');
    final result = collect();
    if (result.exitCode != 0) throw StateError(result.stderr.toString());
    for (final entry in {
      'example.txt': 'terms',
      'example.NOTICE': 'credit',
      for (final name in ['LICENSE', 'NOTICE', 'docs/legal/THIRD_PARTY_LICENSES.md'])
        File(name).uri.pathSegments.last: File(name).readAsStringSync(),
    }.entries) {
      if (File('${temp.path}/out/${entry.key}').readAsStringSync() !=
          entry.value) {
        throw StateError('Incorrect attribution in ${entry.key}');
      }
    }
    if (File('${temp.path}/out/dart.txt').lengthSync() == 0) {
      throw StateError('Empty Dart SDK license');
    }
    print('Notice collection checks passed.');
  } finally {
    temp.deleteSync(recursive: true);
  }
}
