import 'dart:convert';
import 'dart:io';

// Run from the repository root, against the assets actually being shipped.
Future<void> main(List<String> args) async {
  final web = args.length == 1 && args.first == 'web';
  if (!web && (args.length != 2 || args.first != 'desktop')) {
    throw ArgumentError('Expected web or desktop <flutter_assets directory>');
  }
  final project = web ? 'eval_dashboard' : 'desktop';
  final assets = web ? 'eval_dashboard/build/web/assets' : args.last;
  final output = web
      ? 'eval_dashboard/build/web/licenses'
      : 'desktop/build/licenses';
  final config = File('$project/.dart_tool/package_config.json').absolute;
  final packages = jsonDecode(config.readAsStringSync())['packages'] as List;
  final flutter = packages.singleWhere((p) => p['name'] == 'flutter');
  final sdk = Directory.fromUri(config.uri.resolve(flutter['rootUri']))
      .parent
      .parent;
  final cache = '${sdk.path}/bin/cache';
  final fonts = '$cache/artifacts/material_fonts';
  final version = jsonDecode(
    File('$cache/flutter.version.json').readAsStringSync(),
  );

  final notice = File(web ? '$assets/NOTICES' : '$assets/NOTICES.Z');
  final text = web
      ? notice.readAsStringSync()
      : utf8.decode(gzip.decode(notice.readAsBytesSync()));
  final lines = const LineSplitter().convert(text).toSet();
  final lock = File('$project/pubspec.lock').readAsStringSync();
  final hosted = RegExp(
    r'^  (\w+):\n(?:    [^\n]*\n)*?    source: hosted$',
    multiLine: true,
  ).allMatches(lock).map((m) => m[1]!).toSet();
  if (hosted.isEmpty ||
      hosted.length != 'source: hosted'.allMatches(lock).length) {
    throw StateError('Unexpected Pub lockfile layout');
  }
  final missing = {
    ...hosted,
    'skia',
    'icu',
    'flutter',
    'dart',
    if (web) 'dart_evals',
  }.difference(lines);
  if (missing.isNotEmpty) throw StateError('Missing notices for $missing');
  if (web) {
    final check = await Process.run(Platform.resolvedExecutable, [
      'eval_dashboard/tool/setup_sqlite.dart',
      '--verify-build',
    ]);
    if (check.exitCode != 0) throw StateError(check.stderr.toString());
  }

  final files = <String, String>{
    for (final name in ['LICENSE', 'NOTICE'])
      name: name,
    'THIRD_PARTY_LICENSES.md': 'docs/legal/THIRD_PARTY_LICENSES.md',
    'Flutter.txt': '${sdk.path}/LICENSE',
    'Dart.txt': '$cache/dart-sdk/LICENSE',
    'Engine.txt': '$cache/pkg/sky_engine/LICENSE',
    'MaterialIcons.txt': '$fonts/MaterialIcons_LICENSE.txt',
    if (web) 'Roboto.txt': '$fonts/Roboto_LICENSE.txt',
    if (web)
      for (final name in [
        'Apache-2.0',
        'CC0-1.0',
        'compiler-rt.txt',
        'wasi-libc.txt',
        'sqlite3-dart.txt',
        'inputs.sha256',
        'output.sha256',
      ])
        'sqlite-$name': 'eval_dashboard/build/sqlite/notices/$name',
  };
  final icon = File('$assets/fonts/MaterialIcons-Regular.otf');
  final original = File('$fonts/MaterialIcons-Regular.otf');
  final changed = !sameFont(icon, original);
  if (web &&
      !sameFont(
        File('$assets/fonts/fallback/Roboto-Regular.ttf'),
        File('$fonts/Roboto-Regular.ttf'),
      )) {
    throw StateError('Review the bundled Roboto font');
  }
  Directory(output).createSync(recursive: true);
  for (final entry in files.entries) {
    final source = File(entry.value);
    if (source.lengthSync() == 0) throw StateError('Empty ${entry.key}');
    source.copySync('$output/${entry.key}');
  }
  File('$output/ATTRIBUTION.txt').writeAsStringSync(
    [
          'Flutter ${version["frameworkVersion"]} / Dart ${version["dartSdkVersion"]}',
          'Engine ${version["engineRevision"]}',
          'Material Icons by Google https://fonts.google.com/icons',
          'CC BY 4.0 https://creativecommons.org/licenses/by/4.0/',
          changed
              ? 'Modified icon font (Flutter build with glyph subsetting).'
              : 'Original SDK icon font.',
          if (web) 'Roboto by Google, Apache-2.0. See Roboto.txt.',
          if (web)
            'SQLite 3.50.4 core (public domain) with sqlite3.dart 2.9.4 (MIT).',
          if (web) 'SQLite was rebuilt with Debian WASI libc and LLVM compiler-rt. See sqlite-* files.',
          if (web) 'Package and engine notices are in ../assets/NOTICES.',
        ].join('\n') +
        '\n',
  );
  print(
    'Verified ${hosted.length} hosted package names in ${notice.path}. Wrote $output.',
  );
}

bool sameFont(File a, File b) {
  final x = a.readAsBytesSync(), y = b.readAsBytesSync();
  if (x.isEmpty || y.isEmpty) throw StateError('Empty font');
  if (x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}
