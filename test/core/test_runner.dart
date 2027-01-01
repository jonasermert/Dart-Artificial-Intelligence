import 'dart:async';
import 'dart:io';

import '../check.dart' show check;
import '../../cli/jobs.dart';

Future<void> main(List<String> args) async {
  final dir = Directory.systemTemp.createTempSync();
  final jobs = Jobs(dir.path);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final first = Completer<void>();
  final release = Completer<void>();
  var calls = 0;
  server.listen((request) async {
    await request.drain<void>();
    if (++calls == 1) {
      first.complete();
      await release.future;
    }
    request.response.write(
      '{"message":{"role":"assistant","content":"private-result"}}',
    );
    await request.response.close();
  });
  final env = {
    'HOME': dir.path,
    'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}',
  };
  Future<Process> launch(String mode) => Process.start(
    args.isEmpty ? Platform.resolvedExecutable : args.first,
    [if (args.isEmpty) 'agent.dart', 'jobs', mode],
    environment: env,
  );
  Process? child;
  try {
    jobs.add('one', 30, 'private-prompt', 'test');
    jobs.add('two', 30, 'other', 'test');
    check(!jobs.healthy());
    child = await launch('run');
    final log = child.stdout.transform(systemEncoding.decoder).join();
    await first.future.timeout(const Duration(seconds: 30));
    check(jobs.healthy());
    check(await (await launch('tick')).exitCode != 0);
    check(child.kill(ProcessSignal.sigterm));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    release.complete();
    check(await child.exitCode.timeout(const Duration(seconds: 10)) == 0);
    check(!(await log).contains('private') && calls == 1 && !jobs.healthy());
    check(await (await launch('tick')).exitCode == 0 && calls == 2);
    check(
      jobs.use(
            (db) => db
                .select("SELECT * FROM jobs WHERE result='private-result'")
                .length,
          ) ==
          2,
    );
    child = await launch('run');
    for (var i = 0; i < 200 && !jobs.healthy(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    check(jobs.healthy());
    child.kill(ProcessSignal.sigkill);
    await child.exitCode;
    check(!jobs.healthy() && calls == 2);
    print('Runner lock, shutdown and restart passed.');
  } finally {
    if (!release.isCompleted) release.complete();
    child?.kill(ProcessSignal.sigkill);
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
