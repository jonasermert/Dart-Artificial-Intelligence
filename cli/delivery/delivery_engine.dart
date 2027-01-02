import '../../desktop/lib/retrieval/project_memory.dart';
import '../../desktop/lib/delivery/delivery_support.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/delivery/delivery.dart';
import 'delivery_gate.dart';
import '../../desktop/lib/delivery/discovery.dart';
import '../../desktop/lib/delivery/feature_worker.dart';

const autoHelp =
    'dai delivery auto STATE.json CONFIG.json [--publish | --checkpoint DIR | --resume DIR]\n'
    '--publish requires DAI_EVAL_DIR and DAI_JUDGE_MODEL.';

typedef Execute = Future<CheckResult> Function(
  String tool,
  List<String> args, {
  String? input,
});

Future<CheckResult> execute(
  String tool,
  List<String> args, {
  String? input,
}) async {
  final proc = await Process.start(tool, args, runInShell: false);
  final output = <int>[];
  var overflow = false;
  void capture(List<int> chunk) {
    if (output.length + chunk.length > 1024 * 1024) {
      overflow = true;
      proc.kill(ProcessSignal.sigkill);
    } else {
      output.addAll(chunk);
    }
  }

  final streams = Future.wait([
    proc.stdout.forEach(capture),
    proc.stderr.drain<void>(),
  ]);
  try {
    if (input != null) proc.stdin.add(utf8.encode(input));
    await proc.stdin.close();
    final status = await proc.exitCode.timeout(
      Duration(
        seconds: tool == 'docker'
            ? deliveryLimit('DAI_DOCKER_SECONDS', 180, 10, 900)
            : 45,
      ),
    );
    await streams.timeout(const Duration(seconds: 5));
    if (overflow) throw StateError('$tool exceeded output budget.');
    return CheckResult(status, utf8.decode(output, allowMalformed: true));
  } finally {
    proc.kill(ProcessSignal.sigkill);
  }
}

Future<String> _ok(
  Execute call,
  String tool,
  List<String> args, {
  String? input,
}) async {
  final r = await call(tool, args, input: input);
  if (!r.passed)
    throw StateError('$tool ${args.first} failed (exit ${r.code}).');
  return r.log.trimRight();
}

String _nonce() => List.generate(
  12,
  (_) => Random.secure().nextInt(16).toRadixString(16),
).join();

class Sandbox {
  final Execute call;
  final Directory temp;
  final String image;
  final List<String> command, sources, tests;
  final Files originals;
  final File archive;
  final String failureMarker;
  Sandbox(
    this.call,
    this.temp,
    this.image,
    this.command,
    this.sources,
    this.tests,
    this.originals,
    this.archive,
    this.failureMarker,
  );

  Future<CheckResult> run(
    Files changes, {
    Set<String> removed = const {},
    String? pub,
    Operations? resolve,
    bool implementation = false,
  }) async {
    final name = 'dai-${_nonce()}';
    final files = {...originals, ...changes};
    final bindings = <String>[];
    // The container runs as UID 65534. Only relax file read access inside
    // the worker's private directory, never on checkout paths.
    final privateRoot = temp.absolute.path;
    if (FileSystemEntity.typeSync(privateRoot, followLinks: false) !=
            FileSystemEntityType.directory ||
        temp.statSync().mode & 63 != 0 ||
        archive.absolute.path != '$privateRoot/base.tar') {
      throw StateError('Expected private sandbox staging');
    }
    final restricted = <String>[];
    void bind(File f, String to) {
      if (f.absolute.path != '$privateRoot/$to' ||
          FileSystemEntity.typeSync(f.path, followLinks: false) !=
              FileSystemEntityType.file)
        throw StateError('Invalid sandbox input');
      if ((f.statSync().mode & 4) == 0) restricted.add(f.absolute.path);
      if (f.absolute.path.contains(','))
        throw FormatException('Unsupported temporary path.');
      bindings.addAll([
        '--mount',
        'type=bind,src=${f.absolute.path},dst=/input/$to,readonly',
      ]);
    }

    bind(archive, 'base.tar');
    final overlays = <String>[];
    for (final path in {...sources, ...tests, ...changes.keys}) {
      if (!files.containsKey(path)) continue;
      final label = sources.contains(path) ? 'source' : 'test';
      final slot =
          (sources.isNotEmpty && path == sources.first) || path == tests.first
          ? label
          : '$label${overlays.length}';
      final file = File('$privateRoot/$slot');
      if (FileSystemEntity.typeSync(file.path, followLinks: false) ==
          FileSystemEntityType.link)
        throw StateError('Invalid staging link');
      file.writeAsStringSync(files[path]!);
      bind(file, slot);
      overlays.addAll([
        slot,
        path,
        originals.containsKey(path) ? 'existing' : 'new',
      ]);
    }
    if (restricted.isNotEmpty) {
      final mode = await Process.run('/bin/chmod', ['0644', ...restricted]);
      if (mode.exitCode != 0 ||
          restricted.any((path) => (File(path).statSync().mode & 4) == 0))
        throw StateError("Cannot prepare sandbox inputs");
    }
    for (final path in removed) {
      overlays.addAll(['unused', path, 'delete']);
    }
    final token = 'DAI_CHECK_${_nonce()}';
    final args = [
      'run',
      '--rm',
      '--pull=never',
      '--name',
      name,
      '--network=none',
      '--read-only',
      '--cap-drop=ALL',
      '--security-opt=no-new-privileges',
      '--user=65534:65534',
      '--pids-limit=128',
      '--memory=${deliveryLimit('DAI_MEMORY_MIB', 1024, 256, 8192)}m',
      '--cpus=${deliveryLimit('DAI_CPUS', 2, 1, 8)}',
      '--tmpfs',
      '/tmp:rw,nosuid,nodev,size=512m,mode=1777',
      '--env',
      'HOME=/tmp',
      '--env',
      'DART_SUPPRESS_ANALYTICS=true',
      ...bindings,
      '--entrypoint',
      '/bin/sh',
      image,
      '-ec',
      r'''
mkdir /tmp/job
cd /tmp/job
tar -xf /input/base.tar
while [ "$1" != "--" ]; do
  if [ "$3" = delete ]; then
    test -f "$2" && test ! -L "$2" || exit 125
    rm -- "$2"
    shift 3
    continue
  fi
  if [ "$3" = existing ]; then
    test -f "$2" && test ! -L "$2" || exit 125
  else
    test ! -e "$2" && test ! -L "$2" || exit 125
    case "$2" in */*) mkdir -p "${2%/*}" ;; esac
  fi
  cat "/input/$1" > "$2"
  shift 3
done
token=$2
pub=$3
mode=$4
shift 4
if [ "$mode" = resolve ]; then
  if [ "$1" -gt 0 ]; then
    count=$1
    shift
    while [ "$count" -gt 0 ]; do
      "$pub" pub remove --offline --no-example "$1" >&2
      count=$((count - 1))
      shift
    done
  else
    shift
  fi
  if [ "$#" -gt 0 ]; then "$pub" pub add --offline --no-example "$@" >&2; fi
  "$pub" pub get --offline --no-example --enforce-lockfile >&2
  printf '%s\n' "$token"
  base64 < pubspec.yaml | tr -d '\n'
  printf '\n'
  base64 < pubspec.lock | tr -d '\n'
  printf '\n'
  exit 0
fi
if [ "$pub" != none ]; then
  if [ "$mode" = combined ]; then
    "$pub" pub get --offline --no-example --enforce-lockfile >&2
  else
    "$pub" pub get --offline --no-example >&2
  fi
fi
printf '%s\n' "$token"
exec "$@" 2>&1
''',
      'worker',
      ...overlays,
      '--',
      token,
      pub ?? 'none',
      if (resolve != null) ...[
        'resolve',
        resolve.remove.length.toString(),
        ...resolve.remove,
        ...resolve.add,
      ] else ...[
        implementation ? 'combined' : 'check',
        ...command,
      ],
    ];
    late CheckResult result;
    try {
      result = await call('docker', args);
    } on TimeoutException {
      await call('docker', ['rm', '-f', name]);
      rethrow;
    } on StateError {
      await call('docker', ['rm', '-f', name]);
      rethrow;
    }
    if (!result.log.startsWith('$token\n') ||
        result.code < 0 ||
        (result.code >= 124 && result.code <= 159)) {
      if (resolve != null)
        throw StateError(
          'Offline dependency resolution failed (exit ${result.code}). Check the package cache and version constraints.',
        );
      throw StateError('Sandbox setup or execution failed (${result.code}).');
    }
    final log = result.log.substring(token.length + 1);
    if (resolve != null) return CheckResult(result.code, log);
    if (!implementation &&
        changes.isNotEmpty &&
        changes.keys.every(tests.contains) &&
        !log.contains(failureMarker)) {
      throw StateError('Missing expected red failure marker.');
    }
    return CheckResult(result.code, log.substring(max(0, log.length - 1600)));
  }
}

class _Publisher {
  final Execute call;
  final String repo, base, sha;
  _Publisher(this.call, this.repo, this.base, this.sha);

  Future<Packet> api(String path, [Packet? body]) async {
    final args = [
      'api',
      '--hostname',
      'github.com',
      'repos/$repo/$path',
      if (body != null) ...['--method', 'POST', '--input', '-'],
    ];
    final data = jsonDecode(
      await _ok(
        call,
        'gh',
        args,
        input: body == null ? null : jsonEncode(body),
      ),
    );
    if (data is! Packet) throw StateError('Invalid GitHub response.');
    return data;
  }

  Future<void> verify() async {
    if ((await api('git/ref/heads/$base'))['object']['sha'] != sha) {
      throw StateError('Local HEAD differs from the remote base.');
    }
  }

  Future<({String url, String commit})> publish(
    Packet issue,
    Candidate candidate,
    Files original,
    DeliveryGate gate,
    void Function() unchanged,
  ) async {
    final id = issue['id'] as String;
    await gate.checkCandidate(sha, issue, original, candidate);
    await verify();
    unchanged();
    final branch = 'dai/$id-${sha.substring(0, 12)}';
    final parent = await api('git/commits/$sha');
    unchanged();
    final tree = await api('git/trees', {
      'base_tree': parent['tree']['sha'],
      'tree': [
        for (final path in candidate.removed)
          {'path': path, 'mode': '100644', 'type': 'blob', 'sha': null},
        for (final entry in candidate.changes.entries)
          {
            'path': entry.key,
            'mode': '100644',
            'type': 'blob',
            'content': entry.value,
          },
      ],
    });
    final commit = await api('git/commits', {
      'message': 'Implement delivery task $id with regression coverage',
      'tree': tree['sha'],
      'parents': [sha],
    });
    final String hash = commit['sha'];
    final ref = await api('git/refs', {
      'ref': 'refs/heads/$branch',
      'sha': hash,
    });
    if (ref['object']['sha'] != hash)
      throw StateError('Unexpected branch head.');
    final pr = await api('pulls', {
      'head': branch,
      'base': base,
      'draft': true,
      'title': 'Delivery task $id',
      'body':
          'Automated draft based on $sha.\n\nBaseline passed. Regression failed (exit ${candidate.redExit}). Implementation and refactor checks passed. Model review passed on attempt ${candidate.attempts}.\n\nCalibrated evaluation and final candidate checks passed. Review the test and implementation before human approval.'
          '${candidate.operations.isEmpty ? "" : "\n\nOperations\n\n```json\n${jsonEncode(candidate.operations)}\n```"}',
    });
    final String url = pr['html_url'];
    if (!url.startsWith('https://github.com/$repo/pull/') ||
        pr['head']['sha'] != hash ||
        pr['base']['sha'] != sha)
      throw StateError('Check the remote draft and base before proceeding.');
    return (url: url, commit: hash);
  }
}

Future<String> _blob(Execute call, String sha, String path, int limit) async {
  final file = await call('git', ['show', '$sha:$path']);
  if (!file.passed ||
      file.log.contains('\uFFFD') ||
      file.log.contains('\x00') ||
      utf8.encode(file.log).length > limit) {
    throw FormatException('Expected bounded UTF-8 input $path.');
  }
  return file.log;
}

Future<Candidate> _structural(
  Packet request,
  FeatureScope feature,
  Files original,
  Operations ops,
  Sandbox sandbox,
  AskWorker ask,
) async {
  final extra = <String, String>{};
  for (final entry in ops.moves.entries) {
    extra[entry.value] = sandbox.originals[entry.key]!;
  }
  final pub = ops.packages ? ops.pub : null;
  if (ops.packages) {
    final resolved = await sandbox.run({}, resolve: ops, pub: pub);
    final lines = const LineSplitter().convert(resolved.log);
    if (!resolved.passed || lines.length != 2)
      throw StateError('Offline dependency resolution failed.');
    for (final (i, path) in ['pubspec.yaml', 'pubspec.lock'].indexed) {
      final text = utf8.decode(base64Decode(lines[i]));
      if (text.trim().isEmpty || text.contains('\x00') || text.length > 262144)
        throw FormatException('Invalid Pub output.');
      if (sandbox.originals[path] != text) extra[path] = text;
    }
    if (!extra.containsKey('pubspec.yaml'))
      throw StateError('Pub produced no manifest change.');
  }
  final details = {...request, 'operations': ops.summary};
  for (final path in [...ops.removed, if (ops.packages) 'pubspec.yaml']) {
    final to = ops.moves[path];
    final review = await ask('feature-reviewer', {
      'issue': details,
      'target': path,
      'before': sandbox.originals[path],
      'content': extra[to ?? path] ?? '',
      'operation': to != null
          ? 'Move unchanged to $to'
          : ops.removed.contains(path)
          ? 'Delete file'
          : 'Update dependencies',
      'stage': 'Review proposed structural operation before implementation. Reject changes unrelated to the issue.',
    });
    if (review['pass'] != true ||
        review['reason'] is! String ||
        (review['reason'] as String).trim().isEmpty) {
      throw StateError('Structural review rejected $path.');
    }
  }
  final result = await developFeature(
    details,
    feature,
    original,
    ask,
    (changes) => sandbox.run(changes, pub: pub),
    operationContext: {
      for (final e in extra.entries)
        if (e.key != 'pubspec.lock') e.key: e.value,
    },
    combined: (changes) => sandbox.run(
      {...extra, ...changes},
      removed: ops.removed,
      pub: pub,
      implementation: true,
    ),
  );
  return Candidate(
    {...extra, ...result.changes},
    result.attempts,
    result.redExit,
    removed: ops.removed,
    operations: ops.summary,
  );
}

Future<String> runDelivery(
  List<String> args, {
  Execute call = execute,
  required AskWorker ask,
  DeliveryEvaluation? evaluation,
}) async {
  if (args.length == 1 && args.first == '--help') return autoHelp;
  final publish = args.length == 3 && args.last == '--publish';
  final checkpoint =
      args.length == 4 && ['--checkpoint', '--resume'].contains(args[2]);
  if (!publish && !checkpoint && args.length != 2)
    throw FormatException(autoHelp);
  final state = File(args[0]).absolute;
  final config = File(args[1]);
  if (config.lengthSync() > 65536)
    throw FormatException('Configuration exceeds 64 KiB.');
  final spec = jsonDecode(config.readAsStringSync());
  if (spec is! Packet ||
      spec.length != 4 ||
      spec['tasks'] is! Packet ||
      spec['repository'] is! String ||
      spec['base'] is! String ||
      spec['image'] is! String ||
      !RegExp(r'^[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*$')
          .hasMatch(spec['repository']) ||
      !RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_-]*$').hasMatch(spec['base']) ||
      !RegExp(r'^[a-z0-9][a-zA-Z0-9./_:@-]*$').hasMatch(spec['image'])) {
    throw FormatException('Expected repository, base, image and tasks.');
  }
  final lock = File('${state.path}.lock')..createSync(exclusive: true);
  try {
    if (FileSystemEntity.typeSync(state.path, followLinks: false) !=
            FileSystemEntityType.file ||
        state.lengthSync() > 65536)
      throw FormatException('Expected regular queue up to 64 KiB.');
    final initial = state.readAsStringSync();
    final ready = (jsonDecode(deliveryCommand(['ready', state.path])) as List)
        .cast<Packet>()
        .where((issue) => spec['tasks'].containsKey(issue['id']))
        .toList();
    if (ready.isEmpty) return jsonEncode({'status': 'idle'});
    final sha = await _ok(call, 'git', ['rev-parse', '--verify', 'HEAD']);
    if (!RegExp(r'^[0-9a-f]{40}$').hasMatch(sha) ||
        (await _ok(call, 'git', ['rev-parse', '--show-prefix'])).isNotEmpty) {
      throw StateError('Run at the root of a SHA-1 Git checkout.');
    }
    for (final issue in ready) {
      final context = issue['prp'];
      if (context != null &&
          (context['repository'] != spec['repository'] ||
              context['commit'] != sha)) {
        throw StateError('PRP target changed for ${issue['id']}. Review the order against the current repository and HEAD.');
      }
    }
    final limits = deliveryLimits();
    final session = DeliverySession(
      dir: checkpoint ? Directory(args.last).absolute : null,
      maxCalls: limits['calls']!,
      retries: limits['retries']!,
      resume: checkpoint && args[2] == '--resume',
    );
    session.bind({
      'version': 1,
      'sha': sha,
      'state': initial,
      'config': spec,
      'models': {
        for (final e in Platform.environment.entries)
          if (e.key == 'OLLAMA_MODEL' ||
              (e.key.startsWith('DAI_') && e.key.endsWith('_MODEL')))
            e.key: e.value,
      },
    });
    ask = session.wrap(ask);
    final memory = ProjectMemory.open(spec['repository']);
    final publisher = _Publisher(call, spec['repository'], spec['base'], sha);
    late final DeliveryGate gate;
    if (publish) {
      await publisher.verify();
      gate = await (evaluation ?? DeliveryEvaluation.environment()).start(
        session,
      );
    }
    final temp = Directory.systemTemp.createTempSync('dai-worker-');
    try {
      final archive = File('${temp.path}/base.tar');
      await _ok(call, 'git', [
        'archive',
        '--format=tar',
        '--output=${archive.path}',
        sha,
      ]);
      final results = <Packet>[];
      var expected = initial;
      for (final issue in ready) {
        final id = issue['id'] as String;
        final row = spec['tasks'][id];
        if (row is! Packet ||
            row['redMarker'] is! String ||
            (row['redMarker'] as String).trim().length < 4)
          throw FormatException('Expected a redMarker for $id.');
        final options = {...row}..remove('redMarker');
        Selection? selection;
        final additional = <String, String>{};
        if (options.containsKey('discover')) {
          final inventory = Inventory(
            await _ok(call, 'git', [
              'ls-tree',
              options['rag'] == true ? '-rlz' : '-rz',
              sha,
            ]),
          );
          if (options['pub'] != null) {
            if (inventory.entries['pubspec.yaml'] != '100644' ||
                (inventory.entries.containsKey('pubspec.lock') &&
                    inventory.entries['pubspec.lock'] != '100644')) {
              throw FormatException('Expected regular Pub files.');
            }
            additional['pubspec.yaml'] = await _blob(
              call,
              sha,
              'pubspec.yaml',
              12000,
            );
            if (inventory.entries.containsKey('pubspec.lock')) {
              additional['pubspec.lock'] = await _blob(
                call,
                sha,
                'pubspec.lock',
                262144,
              );
            }
          }
          selection = await discover(
            inventory,
            {...issue, 'expectedFailureText': row['redMarker']},
            options,
            ask,
            repository: spec['repository'],
            preferred: memory?.recall(issue) ?? const [],
            manifest: additional['pubspec.yaml'],
            readPinned: (path) => _blob(call, sha, path, 18000),
          );
          for (final path in selection.ops.removed) {
            additional[path] = await _blob(call, sha, path, 18000);
          }
        }
        final feature =
            selection?.scope ??
            (row.containsKey('sources') ? FeatureScope.parse(options) : null);
        final task = feature == null ? Assignment.parse(options) : null;
        final sources = feature?.sources ?? [task!.source];
        final tests = feature?.tests ?? [task!.test];
        final original = <String, String>{};
        for (final path in feature?.paths ?? [...sources, ...tests]) {
          final mode = await _ok(call, 'git', ['ls-tree', sha, '--', path]);
          if (feature != null && feature.create.contains(path)) {
            if (mode.isNotEmpty)
              throw FormatException('Creation path already exists: $path');
            final parts = path.split('/');
            for (var i = 1; i < parts.length; i++) {
              final parent = parts.take(i).join('/');
              final entry = await _ok(call, 'git', [
                'ls-tree',
                sha,
                '--',
                parent,
              ]);
              if (entry.isNotEmpty && !entry.startsWith('040000 tree ')) {
                throw FormatException('Invalid creation parent $parent.');
              }
            }
            continue;
          }
          if (!mode.startsWith('100644 blob ') || !mode.endsWith('\t$path')) {
            throw FormatException('Expected tracked regular file $path.');
          }
          final result = await call('git', ['show', '$sha:$path']);
          if (!result.passed ||
              result.log.contains('\uFFFD') ||
              utf8.encode(result.log).length >
                  (feature == null ? 12000 : 18000)) {
            throw FormatException('Expected small UTF-8 input $path.');
          }
          original[path] = result.log;
        }
        final sandbox = Sandbox(
          call,
          temp,
          spec['image'],
          feature?.command ?? task!.command,
          sources,
          tests,
          {...original, ...additional},
          archive,
          row['redMarker'],
        );
        final before = expected;
        if (state.readAsStringSync() != before) {
          throw StateError('Queue changed before execution.');
        }
        stderr.writeln('Running $id at $sha');
        final request = {...issue, 'expectedFailureText': row['redMarker']};
        final candidate = selection != null && selection.ops.active
            ? await _structural(
                request,
                selection.scope,
                original,
                selection.ops,
                sandbox,
                ask,
              )
            : feature == null
            ? await develop(request, task!, original, ask, sandbox.run)
            : await developFeature(
                request,
                feature,
                original,
                ask,
                sandbox.run,
              );
        void remember() {
          try {
            memory?.remember(
              issue,
              sha,
              candidate.changes.keys,
              candidate.attempts,
            );
          } on Exception {
            stderr.writeln('Could not update project memory.');
          }
        }

        if (!publish) {
          remember();
          results.add({
            'id': id,
            'changes': candidate.changes,
            if (candidate.operations.isNotEmpty)
              'operations': candidate.operations,
            'attempts': candidate.attempts,
          });
          continue;
        }
        void unchanged() {
          if (state.readAsStringSync() != before)
            throw StateError('Queue changed during execution.');
        }

        unchanged();
        final pending = File('${state.path}.${_nonce()}.pending')
          ..createSync(exclusive: true);
        try {
          pending.writeAsStringSync(before);
          void record(String action, String evidence) {
            final actor = action == 'pass' ? 'dai-reviewer' : 'dai-builder';
            final update = deliveryCommand([
              'record',
              pending.path,
              id,
              action,
              actor,
              evidence,
            ]);
            pending.writeAsStringSync('$update\n', flush: true);
          }

          record('start', 'Clean baseline $sha');
          record(
            'red',
            'Regression exit ${candidate.redExit} with expected failure marker',
          );
          record('green', 'Checks passed on attempt ${candidate.attempts}');
          record('refactor', 'Checks passed in fresh container');
          final staged = pending.readAsStringSync();
          record('pass', 'x' * 512);
          pending.writeAsStringSync(staged);
          final receipt = await publisher.publish(
            request,
            candidate,
            {...original, ...additional},
            gate,
            unchanged,
          );
          stderr.writeln(receipt.url);
          record(
            'pass',
            'Model review and evaluation gate passed for ${receipt.commit} ${receipt.url}',
          );
          unchanged();
          expected = pending.readAsStringSync();
          pending.renameSync(state.path);
          remember();
          results.add({'id': id, 'pr': receipt.url, 'phase': 'approve'});
        } finally {
          if (pending.existsSync()) pending.deleteSync();
        }
      }
      return jsonEncode({'base': sha, 'results': results});
    } finally {
      temp.deleteSync(recursive: true);
    }
  } finally {
    lock.deleteSync();
  }
}
