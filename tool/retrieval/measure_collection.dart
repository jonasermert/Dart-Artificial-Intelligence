import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

Future<void> main(List<String> args) async {
  final dir = Directory.systemTemp.createTempSync('collection-measure-');
  try {
    final names = List.generate(64, (i) => 'file$i.md');
    File('${dir.path}/sources.json')
        .writeAsStringSync(jsonEncode({'schema': 1, 'files': names}));
    for (final (i, name) in names.indexed) {
      File('${dir.path}/$name').writeAsStringSync(
        List.generate(3906 + (i < 16 ? 1 : 0), (j) => 'w$j').join(' '),
      );
    }
    for (final command in [
      ['overlap', dir.path, '99'],
      ['coverage', dir.path, '99'],
      ['groups', dir.path, '99'],
      ['overlap-report', dir.path, '99'],
      ['overlap-diff', dir.path, dir.path, '99'],
      ['locate', dir.path, names[0], names[63]],
    ]) {
      final ms = <int>[], rss = <int>[], sizes = <int>[];
      for (int repeat = 0; repeat < 3; repeat++) {
        final timer = Stopwatch()..start();
        final p = await Process.start(args.single, ['kb', ...command]);
        int peak = 0;
        final status = File('/proc/${p.pid}/status');
        final monitor = Timer.periodic(const Duration(milliseconds: 2), (_) {
          try {
            final sample = RegExp(
              r'^VmHWM:\s+(\d+)',
              multiLine: true,
            ).firstMatch(status.readAsStringSync());
            if (sample != null) peak = max(peak, int.parse(sample[1]!));
          } on FileSystemException {}
        });
        final bytesFuture = p.stdout.fold<int>(0, (n, b) => n + b.length);
        final errorsFuture = p.stderr.transform(utf8.decoder).join();
        final code = await p.exitCode;
        final size = await bytesFuture;
        final errors = await errorsFuture;
        monitor.cancel();
        timer.stop();
        if (code != 0 || errors.isNotEmpty) throw StateError(command.first);
        ms.add(timer.elapsedMilliseconds);
        rss.add(peak);
        sizes.add(size);
      }
      ms.sort();
      print(
        '${command.first} median_ms=${ms[1]} sampled_peak_kib=${rss.reduce(max)} stdout_bytes=${sizes.first}',
      );
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
}
