import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 3 || !Platform.isLinux) {
    throw ArgumentError(
      'Pass baseline and candidate native executables on Linux, '
      'with an optional threshold from 1 to 100.',
    );
  }
  final minimum = args.length == 3 ? int.tryParse(args[2], radix: 10) : 99;
  if (minimum == null || minimum < 1 || minimum > 100) {
    throw ArgumentError('Choose a threshold from 1 to 100.');
  }
  final threshold = '$minimum';
  final dir = Directory.systemTemp.createTempSync('collection-compare-');
  try {
    final names = List.generate(64, (i) => 'file$i.md');
    File('${dir.path}/sources.json')
        .writeAsStringSync(jsonEncode({'schema': 1, 'files': names}));
    for (final fixture in [
      'NEAR_DUPLICATES',
      'DISTINCT',
      'MIXED',
      'DENSE',
      'NORMALIZED',
    ]) {
      for (final (i, name) in names.indexed) {
        // Four repeated document variants plus eight distinct variants.
        // Their shared prefixes put nonidentical pairs around 70% overlap.
        // DENSE instead uses a common long prefix and a unique suffix per file.
        // NORMALIZED varies capitalization across a repeated cycle of terms.
        final variant = i < 56 ? i % 4 : i;
        final prefix = 3198 + 22 * (i % 4);
        File('${dir.path}/$name').writeAsStringSync(
          List.generate(3906 + (i < 16 ? 1 : 0), (j) {
            return switch (fixture) {
              'DISTINCT' => 'w${i}x$j',
              'MIXED' when j >= prefix => 'v${variant}x$j',
              'DENSE' when j >= 3700 => 'd${i}x$j',
              'NORMALIZED' =>
                '${j < 6 && (i & (1 << j)) != 0 ? 'W' : 'w'}${j % 3800}',
              _ => 'w$j',
            };
          }).join(' '),
        );
      }
      print(fixture);
      for (final command in [
        ['overlap', dir.path, threshold],
        ['coverage', dir.path, threshold],
        ['groups', dir.path, threshold],
        ['overlap-report', dir.path, threshold],
        ['overlap-diff', dir.path, dir.path, threshold],
        ['locate', dir.path, names[0], names[63]],
      ]) {
        final time = [<int>[], <int>[]], rss = [<int>[], <int>[]];
        String? reference;
        for (var trial = 0; trial < 3; trial++) {
          for (final i in trial.isEven ? [0, 1] : [1, 0]) {
            final watch = Stopwatch()..start();
            final p = await Process.start(args[i], ['kb', ...command]);
            var peak = 0;
            final status = File('/proc/${p.pid}/status');
            final timer = Timer.periodic(const Duration(milliseconds: 2), (_) {
              try {
                final sample = RegExp(
                  r'^VmHWM:\s+(\d+)',
                  multiLine: true,
                ).firstMatch(status.readAsStringSync());
                if (sample != null) peak = max(peak, int.parse(sample[1]!));
              } on FileSystemException {}
            });
            final out = p.stdout.transform(utf8.decoder).join();
            final err = p.stderr.transform(utf8.decoder).join();
            final code = await p.exitCode;
            final value = await out;
            final errors = await err;
            timer.cancel();
            watch.stop();
            if (code != 0 || errors.isNotEmpty) throw StateError(command.first);
            reference ??= value;
            if (value != reference) throw StateError('Output mismatch');
            time[i].add(watch.elapsedMilliseconds);
            rss[i].add(peak);
          }
        }
        for (final times in time) times.sort();
        print(
          '${command.first} baseline=${time[0][1]} optimized=${time[1][1]} '
          'rss=${rss[0].reduce(max)}/${rss[1].reduce(max)} '
          'identical output bytes=${utf8.encode(reference!).length}',
        );
      }
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
}
