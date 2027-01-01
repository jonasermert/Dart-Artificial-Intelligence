import 'dart:io';

import '../../cli/delivery/delivery_engine.dart';
import '../../desktop/lib/delivery/autonomous.dart';
import '../../tool/checks/docker_readiness.dart';

/// Exercise the production sandbox with fixed code and an existing local image.
Future<void> main(List<String> args) async {
  final arm = args.length == 2 && args.last == '--arm64';
  if (arm) args = [args.first];
  final dry = args.length == 1 && args.single == '--check-mounts';
  if (!dry) {
    if (args.length != 1 ||
        !RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9./_:@-]*$').hasMatch(args.single)) {
      throw FormatException('Expected one local Dart SDK image');
    }
    final issue = await dockerReadiness(args.single, arm, (command) async {
      final result = await execute('docker', command);
      return result.passed ? result.log : null;
    });
    if (issue != null) {
      stderr.writeln(issue.reason);
      exitCode = issue.code;
      return;
    }
  }
  final temp = Directory.systemTemp.createTempSync('dai-docker-');
  try {
    final archive = File('${temp.path}/base.tar');
    const source = 'int answer()=>1;\n';
    final guard = arm ? "import 'dart:ffi' show Abi;\n" : '';
    final verify = arm
        ? "if(Abi.current()!=Abi.linuxArm64)throw StateError('Expected ARM64 sandbox');"
        : '';
    final test =
        "${guard}import 'value.dart';\nvoid main(){${verify}if(answer()<1) throw StateError('baseline');}\n";
    final regression =
        "${guard}import 'value.dart';\nvoid main(){${verify}if(answer()!=2) throw StateError('expected two');}\n";
    for (final e in {'value.dart': source, 'check.dart': test}.entries) {
      File('${temp.path}/${e.key}').writeAsStringSync(e.value);
    }
    final tar = await Process.run('tar', [
      '-cf',
      archive.path,
      '-C',
      temp.path,
      'value.dart',
      'check.dart',
    ]);
    if (tar.exitCode != 0) throw StateError('Cannot create sandbox fixture');
    // Reproduce restrictive host permissions even under a permissive umask.
    final restricted = await Process.run('/bin/chmod', ['0600', archive.path]);
    if (restricted.exitCode != 0 || (archive.statSync().mode & 4) != 0)
      throw StateError('Expected owner-only archive');
    Future<CheckResult> fixture(
      String tool,
      List<String> args, {
      String? input,
    }) async {
      if (dry && tool == 'docker' && args.first == 'rm')
        return CheckResult(0, '');
      if (dry && (tool != 'docker' || args.first != 'run'))
        throw StateError('Unexpected command in dry run');
      if (tool != 'docker' || args.first != 'run')
        return execute(tool, args, input: input);
      final mounts = args.where((s) => s.startsWith('type=bind,')).toList();
      if (mounts.length != 3 ||
          !args.contains('--network=none') ||
          !args.contains('--user=65534:65534') ||
          !args.contains('--read-only') ||
          !args.contains('--pull=never'))
        throw StateError('Unexpected sandbox flags');
      // Assert production permissions without repairing fixture inputs.
      for (final slot in ['base.tar', 'source', 'test']) {
        final path = '${temp.path}/$slot';
        if (!mounts.contains('type=bind,src=$path,dst=/input/$slot,readonly') ||
            FileSystemEntity.typeSync(path, followLinks: false) !=
                FileSystemEntityType.file)
          throw StateError('Unexpected fixture mount');
        if ((File(path).statSync().mode & 4) == 0 ||
            (temp.statSync().mode & 63) != 0) {
          throw StateError('Unreadable mount or exposed staging directory');
        }
      }
      if (dry) {
        final token = args.singleWhere((s) => s.startsWith('DAI_CHECK_'));
        return CheckResult(0, '$token\n');
      }
      return execute(tool, args, input: input);
    }

    final sandbox = Sandbox(
      fixture,
      temp,
      dry ? 'dart:stable' : args.single,
      ['dart', 'check.dart'],
      ['value.dart'],
      ['check.dart'],
      {'value.dart': source, 'check.dart': test},
      archive,
      'expected two',
    );
    final baseline = await sandbox.run({});
    if (!baseline.passed) throw StateError('Baseline failed');
    if (dry) {
      print('Fixture mount checks passed without starting Docker.');
      return;
    }
    final red = await sandbox.run({'check.dart': regression});
    if (red.passed || !red.log.contains('expected two'))
      throw StateError('Missing red evidence');
    for (var i = 0; i < 2; i++) {
      final green = await sandbox.run({
        'value.dart': 'int answer()=>2;\n',
        'check.dart': regression,
      }, implementation: true);
      if (!green.passed) throw StateError('Green run failed');
    }
    print('Docker baseline, red, green and rerun passed.');
  } finally {
    temp.deleteSync(recursive: true);
  }
}
