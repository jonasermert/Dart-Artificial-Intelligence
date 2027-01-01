import 'dart:async';
import 'dart:io';

import '../desktop/lib/core/core.dart';

class Jobs extends Store {
  Jobs(super.home);
  void add(String name, int minutes, String prompt, String model) {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,60}$').hasMatch(name) ||
        minutes < 1 ||
        minutes > 525600 ||
        prompt.trim().isEmpty)
      throw FormatException('jobs add NAME MINUTEN "Aufgabe"');
    use(
      (db) => db.execute("INSERT INTO jobs VALUES(?,?,?,?,?,?)", [
        name,
        minutes,
        DateTime.now().millisecondsSinceEpoch,
        prompt,
        model,
        '',
      ]),
    );
  }

  File get _lock => File('$home/.dai/runner.lock');
  File get _pulse => File('$home/.dai/runner.pulse');

  bool healthy() {
    if (!_pulse.existsSync() || !_lock.existsSync()) return false;
    final age = DateTime.now().difference(_pulse.lastModifiedSync());
    if (age.isNegative || age.inSeconds > 45) return false;
    final probe = _lock.openSync(mode: FileMode.append);
    try {
      probe.lockSync();
      return false;
    } on FileSystemException catch (e) {
      // EAGAIN or EACCES from a conflicting POSIX record lock.
      if (![11, 13, 35].contains(e.osError?.errorCode)) rethrow;
      return true;
    } finally {
      probe.closeSync();
    }
  }

  Future<void> tick({Model? backend, bool service = false}) async {
    _lock.parent.createSync(recursive: true);
    final handle = _lock.openSync(mode: FileMode.append);
    final stop = Completer<void>();
    final signals = <StreamSubscription<ProcessSignal>>[];
    Timer? timer;
    try {
      try {
        handle.lockSync();
      } on FileSystemException {
        throw StateError('Cannot acquire the job runner lock.');
      }
      if (service) {
        for (final signal in [ProcessSignal.sigterm, ProcessSignal.sigint]) {
          signals.add(
            signal.watch().listen((_) {
              if (!stop.isCompleted) stop.complete();
            }),
          );
        }
        void heartbeat() => _pulse.writeAsStringSync('running');
        heartbeat();
        timer = Timer.periodic(const Duration(seconds: 10), (_) => heartbeat());
      }
      do {
        await _due(backend, () => stop.isCompleted, service);
        if (!service || stop.isCompleted) break;
        await stop.future.timeout(
          const Duration(seconds: 15),
          onTimeout: () {},
        );
      } while (!stop.isCompleted);
    } finally {
      timer?.cancel();
      for (final sub in signals) {
        await sub.cancel();
      }
      try {
        if (timer != null && _pulse.existsSync()) _pulse.deleteSync();
      } finally {
        handle.closeSync();
      }
    }
  }

  Future<void> _due(
    Model? backend,
    bool Function() stopping,
    bool service,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final due = use(
      (db) => db
          .select('SELECT * FROM jobs WHERE due<=?', [now])
          .map((r) => Map<String, dynamic>.from(r))
          .toList(),
    );
    for (final row in due) {
      if (stopping()) break;
      final next = now + 60000 * (row['minutes'] as int);
      final name = row['name'] as String;
      final claimed = use((db) {
        db.execute('UPDATE jobs SET due=? WHERE name=? AND due=?', [
          next,
          name,
          row['due'],
        ]);
        return db.updatedRows == 1;
      });
      if (!claimed) continue;
      String result;
      try {
        final agent = Agent(null, row['model'], false, confirm: (_) => false);
        result = await agent.run(row['prompt'], backend: backend);
      } catch (e) {
        result = 'Fehler: $e';
      }
      use(
        (db) => db.execute('UPDATE jobs SET result=? WHERE name=? AND due=?', [
          result,
          name,
          next,
        ]),
      );
      if (!service) print(clean('$name · $result'));
    }
  }

  Future<void> cli(List<String> args) async {
    switch (args) {
      case ['add', final name, final interval, ...final task]:
        add(
          name,
          int.parse(interval),
          task.join(' '),
          Platform.environment['OLLAMA_MODEL'] ?? 'qwen3:4b',
        );
        print('Gespeichert. Starte dai jobs run.');
      case ['remove', final name]:
        use((db) => db.execute('DELETE FROM jobs WHERE name=?', [name]));
      case ['list']:
        for (final r in use((db) => db.select('SELECT * FROM jobs'))) {
          print(
            clean(
              '${r["name"]} · ${r["minutes"]} min · ${DateTime.fromMillisecondsSinceEpoch(r["due"])}\n${r["prompt"]}\n${r["result"]}',
            ),
          );
        }
      case ['tick']:
        await tick();
      case ['run']:
        await tick(service: true);
      case ['health']:
        final ok = healthy();
        print(ok ? 'running' : 'unavailable');
        if (!ok) exitCode = 1;
      default:
        throw FormatException(
          'jobs add NAME MINUTEN AUFGABE | list | run | health | tick | remove NAME',
        );
    }
  }
}
