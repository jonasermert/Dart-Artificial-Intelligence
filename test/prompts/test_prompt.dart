import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/prompts/prompt_template.dart';

void check(bool value) {
  if (!value) throw StateError('Unexpected prompt result.');
}

void reject(void Function() f) {
  try {
    f();
  } on FormatException {
    return;
  }
  throw StateError('Expected rejection.');
}

Future<void> main() async {
  const path = 'examples/prompts/lesson.prompt.json';
  final lesson = PromptTemplate.open(path);
  check(lesson.fields.join(',') == 'topic,audience');
  for (final body in ['{{Bad}}', '{{a}} {{', '{{{a}}}', 'no slots']) {
    reject(
      () =>
          PromptTemplate.parse({'schema': 1, 'name': 'bad', 'template': body}),
    );
  }
  reject(
    () => PromptTemplate.parse({
      'schema': 1,
      'name': 'x',
      'template': '{{x}}',
      'shell': true,
    }),
  );
  const input = 'examples/prompts/values.json';
  check(renderFiles(path, input).endsWith('about rainbows.'));
  check(
    lesson
        .render({'topic': '{{audience}}', 'audience': 'kids'})
        .endsWith('about {{audience}}.'),
  );
  for (final values in [
    {'topic': 'x'},
    {'topic': 'x', 'audience': ' '},
    {'extra': 'x', 'topic': 'x', 'audience': 'y'},
  ]) {
    reject(() => lesson.render(values));
  }
  final tmp = Directory.systemTemp.createTempSync();
  try {
    final dir = createStarter(tmp);
    check(createStarter(tmp).path != dir.path);
    check(
      renderFiles(
        '${dir.path}/rewrite.prompt.json',
        '${dir.path}/rewrite.values.json',
      ).contains('friendly'),
    );
  } finally {
    tmp.deleteSync(recursive: true);
  }
  final collection = Directory.systemTemp.createTempSync();
  try {
    final dir = createStarter(collection);
    final items = promptCatalog(dir);
    check(
      items.length == 2 &&
          items.first['name'] == 'lesson' &&
          !items.first.containsKey('template'),
    );
    File(path).copySync('${dir.path}/extra.prompt.json');
    reject(() => promptCatalog(dir));
  } finally {
    collection.deleteSync(recursive: true);
  }
  final flow = promptFlow(renderFiles(path, input));
  check(flow['steps'].single['prompt'] == renderFiles(path, input));
  final origin = Uri.parse('http://127.0.0.1:11434');
  final review = PromptReview('test', 'a', origin);
  check(review.digest != PromptReview('test', 'b', origin).digest);
  check(review.digest != PromptReview('other', 'a', origin).digest);
  check(
    review.digest !=
        PromptReview('test', 'a', origin.replace(port: 11435)).digest,
  );
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  server.listen((req) async {
    calls++;
    final data = jsonDecode(await utf8.decoder.bind(req).join());
    check(
      !data.containsKey('tools') &&
          data['model'] == 'fixture' &&
          req.uri.path == '/api/chat',
    );
    check(jsonDecode(data['messages'].last['content'])['task'] == 'my task');
    req.response.write(
      jsonEncode({
        'message': {'role': 'assistant', 'content': 'complete'},
      }),
    );
    await req.response.close();
  });
  try {
    final task = PromptReview(
      'my task',
      'fixture',
      origin.replace(port: server.port),
    );
    reject(() => task.execute(review.digest));
    check(calls == 0);
    check(
      jsonDecode(await task.execute(task.digest))['output'] == 'complete' &&
          calls == 1,
    );
  } finally {
    await server.close(force: true);
  }
  final suite = jsonDecode(
    File('examples/prompts/cases.json').readAsStringSync(),
  );
  check(lesson.verifyCases(suite)['passed'] == 2);
  suite['cases'][0]['expected'] = 'secret';
  final report = lesson.verifyCases(suite);
  check(
    report['passed'] == 1 &&
        !jsonEncode(report).contains('secret') &&
        !jsonEncode(report).contains('rainbows'),
  );
  suite['cases'][0]['id'] = 'literal';
  reject(() => lesson.verifyCases(suite));
}
