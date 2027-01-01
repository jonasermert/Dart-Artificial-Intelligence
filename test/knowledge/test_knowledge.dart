import 'dart:convert';
import 'dart:io';

import '../check.dart' show check;
import '../../desktop/lib/knowledge/knowledge.dart';

void reject(void Function() work) {
  try {
    work();
  } on FormatException {
    return;
  }
  throw StateError('Expected invalid data');
}

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync();
  try {
    final source = SourceBook.open('examples/knowledge');
    check(source.texts.length == 2);
    final manifest = File('${dir.path}/sources.json');
    void configure(List<String> files) =>
        manifest.writeAsStringSync(jsonEncode({'schema': 1, 'files': files}));
    File('${dir.path}/note.md').writeAsStringSync('private');
    Link('${dir.path}/link.md').createSync('note.md');
    for (final files in [
      ['../note.md'],
      ['.hidden.md'],
      ['note.md', 'note.md'],
      ['link.md'],
      ['credentials.txt'],
    ]) {
      configure(files);
      reject(() => SourceBook.open(dir.path));
    }
    configure(['note.md']);
    check(SourceBook.open('${dir.path}/.//').texts.length == 1);
    if (!Platform.isWindows) {
      final linkedRoot = Link('${dir.path}/linked-root')..createSync(dir.path);
      for (final suffix in ['', '/', '/.', '//./']) {
        reject(() => SourceBook.open('${linkedRoot.path}$suffix'));
      }
      final saved = manifest.renameSync('${dir.path}/manifest-copy.json');
      Link(manifest.path).createSync(saved.path);
      reject(() => SourceBook.open('${dir.path}/'));
      Link(manifest.path).deleteSync();
      saved.renameSync(manifest.path);
    }
    check(!jsonEncode(SourceBook.open(dir.path).hashes).contains('private'));
    final hits = source.search('greenhouse sunrise');
    check(
      hits.first['file'] == 'garden.md' &&
          hits.first['line'] == 3 &&
          hits.first['score'] == 4,
    );
    check(source.search('unrelated').isEmpty);
    reject(() => source.search('!!!'));
    File('${dir.path}/note.md').writeAsStringSync('${"a" * 599}🌱 Café\nCafé');
    final unicode = SourceBook.open(dir.path).search('CAFÉ');
    check(unicode.length == 2 && unicode.first['offset'] == 599);
    File('${dir.path}/note.md').writeAsStringSync(
      'किताब\nक\ncafe\u0301\ncafe\nمَرْحَبًا\nم\nمی\u200cروم\nمی',
    );
    final marked = SourceBook.open(dir.path);
    check(marked.search('किताब').single['line'] == 1);
    check(marked.search('क').single['line'] == 2);
    check(marked.search('cafe').single['line'] == 4);
    check(marked.search('cafe\u0301').single['line'] == 3);
    check(marked.search('مَرْحَبًا').single['score'] == 3);
    check(marked.preview('م').passages.single['line'] == 6);
    check(marked.search('कि', phrase: true).single['line'] == 1);
    check(marked.search('می\u200cروم').single['line'] == 7);
    check(marked.search('می').single['line'] == 8);
    final baseline = jsonDecode(await knowledgeCommand(['list', dir.path]));
    File('${dir.path}/note.md').writeAsStringSync('updated');
    check(
      SourceBook.open(dir.path).changes(baseline)['changed'].single ==
          'note.md',
    );
    final delta = source.changes(baseline);
    check(delta['added'].length == 2 && delta['removed'].single == 'note.md');
    reject(
      () => source.changes({
        'schema': 1,
        'sources': {'bad': 'invalid'},
      }),
    );
    final preview = source.preview('greenhouse');
    check(
      preview.passages.single['file'] == 'garden.md' &&
          !preview.payload.contains('Friday'),
    );
    preview.requireApproval(preview.digest);
    check(preview.digest != source.preview('sunrise').digest);
    File('${dir.path}/note.md')
        .writeAsStringSync(('text ' + '🌱' * 290 + '\n') * 10);
    final bounded = SourceBook.open(dir.path).preview('text');
    check(
      bounded.passages.isNotEmpty &&
          bounded.passages.length <= 5 &&
          bounded.report['bytes'] <= 8192,
    );
    reject(() => preview.citation(1, 'made up'));
    reject(() => preview.citation(2, 'greenhouse'));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var calls = 0;
    server.listen((req) async {
      final data = jsonDecode(await utf8.decoder.bind(req).join());
      check(
        jsonDecode(data['messages'].last['content'])['inputs']['stdin'] ==
            preview.payload,
      );
      calls++;
      req.response.write(
        jsonEncode({
          'message': {
            'role': 'assistant',
            'content': jsonEncode({
              'answer': 'At sunrise',
              'id': 1,
              'quote': 'opens at sunrise',
            }),
          },
        }),
      );
      await req.response.close();
    });
    final url = Uri.parse('http://127.0.0.1:${server.port}');
    late Map<String, dynamic> answer;
    try {
      try {
        await preview.ask('stale', origin: url, model: 'fake');
        throw Exception('Expected rejection');
      } on StateError {
        check(calls == 0);
      }
      answer = await preview.ask(preview.digest, origin: url, model: 'fake');
      check(answer['citation']['line'] == 3 && calls == 1);
    } finally {
      await server.close(force: true);
    }
    check(source.verifyCitation(answer)['evidenceMatches'] == true);
    reject(
      () => source.verifyCitation({
        ...answer,
        'citation': {...answer['citation'], 'line': 99},
      }),
    );
    reject(() => source.verifyCitation({...answer, 'digest': 'wrong'}));
    reject(() => SourceBook.open(dir.path).verifyCitation(answer));
    final saved = File('${dir.path}/answer.json')
      ..writeAsStringSync(jsonEncode(answer));
    check(
      jsonDecode(
            await knowledgeCommand([
              'verify',
              'examples/knowledge',
              saved.path,
            ]),
          )['line'] ==
          3,
    );
    final task = KnowledgeTask.open(
      'examples/knowledge',
      'greenhouse',
      'examples/notes.json',
    );
    reject(
      () => KnowledgeTask.open(
        'examples/knowledge',
        'greenhouse',
        'examples/brief.json',
      ),
    );
    check(task.plan['approval'] != preview.digest);
    try {
      await task.execute(preview.digest, origin: url, model: 'fake');
      throw Exception('Expected rejection');
    } on StateError catch (e) {
      check(e.message.contains('Review the current workflow'));
    }
    final fixture = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    int sent = 0;
    fixture.listen((req) async {
      final data = jsonDecode(await utf8.decoder.bind(req).join());
      final inputs = jsonDecode(data['messages'].last['content'])['inputs'];
      if (sent++ == 0) {
        check(inputs['stdin'] == task.evidence.payload);
      } else {
        check(inputs['extract'] == 'ok' && !inputs.containsKey('stdin'));
      }
      req.response.write('{"message":{"role":"assistant","content":"ok"}}');
      await req.response.close();
    });
    try {
      check(
        jsonDecode(
                  await task.execute(
                    task.plan['approval'],
                    origin: Uri.parse('http://127.0.0.1:${fixture.port}'),
                    model: 'tiny',
                  ),
                )['output'] ==
                'ok' &&
            sent == 2,
      );
    } finally {
      await fixture.close(force: true);
    }
    final suite = jsonDecode(
      File('examples/retrieval.json').readAsStringSync(),
    );
    final report = source.evaluateSearch(suite);
    check(
      report['passed'] == 3 &&
          report['firstPlace'] == 2 &&
          !jsonEncode(report).contains('greenhouse'),
    );
    suite['cases'][0]['line'] = 100;
    check(source.evaluateSearch(suite)['passed'] == 2);
    suite['cases'][0]['id'] = 'absent';
    reject(() => source.evaluateSearch(suite));
    final copy = exportCollection('examples/knowledge', dir);
    check(verifyCollection(copy.path)['files'] == 2);
    check(
      SourceBook.open(copy.path).preview('greenhouse').digest == preview.digest,
    );
    final extra = File('${copy.path}/extra.txt')..writeAsStringSync('private');
    reject(() => verifyCollection(copy.path));
    extra.deleteSync();
    File('${copy.path}/garden.md').writeAsStringSync('tampered');
    reject(() => verifyCollection(copy.path));
    final isolated = exportCollection(dir.path, dir);
    check(!File('${isolated.path}/answer.json').existsSync());
    // Additional checks
    print('Knowledge checks passed.');
  } finally {
    dir.deleteSync(recursive: true);
  }
}
