import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../cli/delivery/delivery_gate.dart';
import '../../desktop/lib/delivery/delivery_support.dart';
import '../../tool/fixtures/delivery_eval_fixture.dart';

void check(bool value, String message) {
  if (!value) throw StateError(message);
}

Future<void> blocked(Future<void> Function() action, String reason) async {
  try {
    await action();
  } catch (e) {
    check(
      e.toString().contains(reason) && !e.toString().contains('private-text'),
      'Unexpected failure for $reason',
    );
    return;
  }
  throw StateError('Expected rejection for $reason');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('dai-evaluation-');
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final models = <String>[];
  var mode = 'pass';
  try {
    final fixture = await evaluationFixture();
    final env = {
      'DAI_OLLAMA_URL': 'http://127.0.0.1:${server.port}',
      'DAI_EVAL_DIR': dir.path,
      'DAI_BUILDER_MODEL': fixture.builder,
      'DAI_JUDGE_MODEL': fixture.judge,
    };
    void write(String name, Packet data) =>
        File('${dir.path}/$name.json').writeAsStringSync(jsonEncode(data));
    final issue = {'id': 'offset', 'acceptance': 'Return two'};
    final original = {
      'lib/a.dart': 'int a()=>1;',
      'pubspec.lock': 'private-text',
    };
    final candidate = Candidate(
      {'lib/a.dart': 'int a()=>2;', 'pubspec.lock': 'private-text'},
      1,
      1,
      removed: {'old.dart'},
    );
    const sha = '0123456789012345678901234567890123456789';
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      check(
        request.uri.path == '/api/chat' &&
            !body.containsKey('tools') &&
            body['messages'].length == 1 &&
            body['messages'][0]['role'] == 'user',
        'Tool access or shared history',
      );
      final String prompt = body['messages'][0]['content'];
      final String model = body['model'];
      models.add(model);
      String answer;
      if (model == fixture.builder) {
        check(prompt == 'Return 42', 'Wrong baseline prompt');
        answer = mode == 'regression' ? '41' : '42';
      } else {
        check(
          model == fixture.judge && !prompt.contains('private-text'),
          'Unexpected judge or leaked lockfile',
        );
        final data = jsonDecode(
          prompt.substring(prompt.indexOf('Input: ') + 7),
        );
        final patch = data['question'] != 'Return 42';
        if (patch) {
          final input = jsonDecode(data['question']),
              output = jsonDecode(data['candidate']);
          check(
            input['base'] == sha &&
                input['issue']['acceptance'] == 'Return two' &&
                input['original']['lib/a.dart'] == original['lib/a.dart'] &&
                output['changes']['lib/a.dart'] ==
                    candidate.changes['lib/a.dart'] &&
                output['removed'].single == 'old.dart' &&
                output['lockfileChanged'] == true,
            'Candidate not bound to task',
          );
        }
        answer = (patch && mode == 'malformed') || mode == 'invalidSuiteVerdict'
            ? 'private-text'
            : jsonEncode({
                'pass': mode != (patch ? 'veto' : 'semantic'),
                'reason': 'fixture match',
              });
      }
      request.response.write(
        jsonEncode({
          'message': {'role': 'assistant', 'content': answer},
          'done': true,
        }),
      );
      await request.response.close();
    });
    DeliverySession budget(int n) => DeliverySession(maxCalls: n, retries: 0);
    Future<DeliveryGate> start({int limit = 3}) =>
        DeliveryEvaluation.environment(environment: env).start(budget(limit));
    await blocked(() async {
      await start();
    }, 'baseline.json');
    write('baseline', fixture.baseline);
    await blocked(() async {
      await start();
    }, 'reviewed.json');
    File('${dir.path}/reviewed.json').writeAsStringSync('private-text');
    await blocked(() async {
      await start();
    }, 'Invalid reviewed.json');
    write('reviewed', fixture.review);
    env['DAI_JUDGE_MODEL'] = 'builder:latest';
    await blocked(() async {
      await start();
    }, 'distinct');
    env['DAI_JUDGE_MODEL'] = fixture.judge;
    await blocked(() async {
      await start(limit: 2);
    }, 'DAI_MAX_CALLS');
    write('reviewed', {...fixture.review, 'source': fixture.baseline['time']});
    await blocked(() async {
      await start();
    }, 'calibrationSource');
    write('reviewed', {
      ...fixture.review,
      'labels': (fixture.review['labels'] as List).take(29).toList(),
    });
    await blocked(() async {
      await start();
    }, 'insufficientCoverage');
    write('reviewed', fixture.review);
    final plan = DeliveryEvaluation.environment(environment: env).preflight(3);
    check(
      plan["evaluationCalls"] == 2 &&
          plan["remainingForWorkersAndPatches"] == 1 &&
          plan["agreement"] == 1 &&
          !jsonEncode(plan).contains("Return 42"),
      "Incorrect private plan",
    );
    check(models.isEmpty, 'Preflight contacted a model');
    mode = 'regression';
    await blocked(() async {
      await start();
    }, 'regression');
    check(models.join(',') == 'builder', 'A regression reached the judge');
    mode = 'semantic';
    await blocked(() async {
      await start();
    }, 'semanticFailure');
    mode = 'invalidSuiteVerdict';
    await blocked(() async {
      await start();
    }, 'Invalid evaluation report');
    for (final scenario in ['veto', 'malformed', 'pass']) {
      mode = scenario;
      models.clear();
      final gate = await start();
      Future<void> assess() =>
          gate.checkCandidate(sha, issue, original, candidate);
      if (mode == 'pass') {
        await assess();
      } else {
        await blocked(
          assess,
          mode == 'veto' ? 'rejected' : 'Invalid candidate verdict',
        );
      }
      await blocked(assess, 'budget exhausted');
      check(
        models.join(',') == 'builder,independent,independent',
        'Unexpected model order',
      );
    }
    print(
      'Publication preflight, tool-free HTTP, patch veto and budget checks passed.',
    );
  } finally {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  }
}
