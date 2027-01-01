import 'dart:convert';
import 'dart:io';

import '../../desktop/lib/prompts/prompt_batch.dart';
import '../../desktop/lib/prompts/prompt_template.dart';
import 'test_prompt.dart' show check, reject;

Future<void> main() async {
  const path = 'examples/prompts/lesson.prompt.json';
  const file = 'examples/prompts/batch.json';
  final batch = PromptBatch.open(path, file);
  final template = PromptTemplate.open(path);
  final source = jsonDecode(File(file).readAsStringSync());
  check(
    batch.rows.length == 2 &&
        !jsonEncode(batch.inspection).contains('rainbows'),
  );
  final first = source['rows'].first;
  for (final rows in [
    [],
    [first, first],
    List.filled(21, first),
    [
      first,
      {'id': 'bad', 'values': {}},
    ],
  ]) {
    reject(() => PromptBatch.parse(template, {'schema': 1, 'rows': rows}));
  }
  check(
    PromptBatch.parse(
          template,
          batch.select(['motion', 'light']),
        ).rows.first.id ==
        'light',
  );
  reject(() => batch.select(['light', 'light']));
  reject(() => batch.select(['missing']));
  check(batch.duplicates.isEmpty);
  final repeated = PromptBatch.parse(template, {
    'schema': 1,
    'rows': [
      first,
      {'id': 'other', 'values': first['values']},
    ],
  });
  check(repeated.duplicates.single.join(',') == 'light,other');
  check(compareTemplates(template, template, source)['changes'].isEmpty);
  final revised = PromptTemplate.parse({
    'schema': 1,
    'name': 'updated',
    'template': '${template.body}!',
  });
  final delta = compareTemplates(template, revised, source);
  check(
    delta['changes'].length == 2 &&
        delta['changes'].first['deltaBytes'] == 1 &&
        !jsonEncode(delta).contains('rainbows'),
  );
  final origin = Uri.parse('http://127.0.0.1:11434');
  final review = BatchReview(batch, origin, 'fixture', 2);
  reject(() => BatchReview(batch, origin, 'fixture', 1));
  reject(() => BatchReview(batch, origin, 'fixture', 21));
  check(review.digest != BatchReview(batch, origin, 'fixture', 3).digest);
  check(review.digest != BatchReview(batch, origin, 'other', 2).digest);
  check(
    review.digest !=
        BatchReview(batch, origin.replace(port: 1234), 'fixture', 2).digest,
  );
  final reversed = PromptBatch.parse(template, {
    'schema': 1,
    'rows': source['rows'].reversed.toList(),
  });
  check(review.digest != BatchReview(reversed, origin, 'fixture', 2).digest);
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  var calls = 0;
  server.listen((request) async {
    final data = jsonDecode(await utf8.decoder.bind(request).join());
    check(!data.containsKey('tools') && data['model'] == 'fixture');
    calls++;
    if (calls == 1) {
      request.response.statusCode = 503;
    } else {
      request.response.write(
        jsonEncode({
          'message': {'role': 'assistant', 'content': 'done'},
        }),
      );
    }
    await request.response.close();
  });
  late Map<String, dynamic> report;
  try {
    final actual = BatchReview(
      batch,
      origin.replace(port: server.port),
      'fixture',
      2,
    );
    reject(() => actual.execute(review.digest));
    check(calls == 0);
    report = await actual.execute(actual.digest);
    check(
      calls == 2 &&
          report['failed'] == 1 &&
          report['results'].last['output'] == 'done',
    );
  } finally {
    await server.close(force: true);
  }
  check(
    PromptBatch.parse(template, batch.retry(report)).rows.single.id == 'light',
  );
  reject(() => reversed.retry(report));
  reject(() => batch.retry({...report, 'failed': 2}));
  reject(
    () => batch.retry({
      ...report,
      'results': report['results'].reversed.toList(),
    }),
  );
  reject(
    () => batch.retry({
      ...report,
      'failed': 0,
      'results': [
        {'id': 'light', 'output': 'ok'},
        report['results'].last,
      ],
    }),
  );
  final hostile = jsonDecode(jsonEncode(report));
  hostile['results'].last['output'] = 'text\r\n# Hidden\n<script>\u001b';
  final markdown = batch.markdown(hostile);
  check(
    markdown.contains('    # Hidden\n    <script>') &&
        !markdown.contains('\u001b') &&
        !markdown.contains('rainbows'),
  );
}
