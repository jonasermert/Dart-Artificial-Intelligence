import 'review.dart';

void check(bool ok) {
  if (!ok) throw StateError('failed');
}

Future<void> main() async {
  final job = <String, dynamic>{'number': 4, 'kind': 'pr', 'revision': 'abc'};
  Future<dynamic> api(String path, Json? body) async {
    check(body == null);
    if (path.endsWith('per_page=30'))
      return [
        {'filename': '.env', 'patch': '+never_send'},
        {
          'filename': 'lib/a.dart',
          'patch': '@@ -4,1 +4,2 @@\n-old\n+new\n+more',
        },
      ];
    return {
      'state': 'open',
      'head': {'sha': 'abc'},
      'title': 'Test',
    };
  }

  final result = await draft(
    job,
    api,
    model: (text) async {
      check(text.contains('+new') && !text.contains('never_send'));
      return '{"summary":"Demo","suggestion":{"line":4,"path":"lib/a.dart","replacement":"newer"}}';
    },
  );
  check(result['suggestion']['side'] == 'RIGHT');
  check(
    !(await draft(
      job,
      api,
      model: (_) async => '{"summary":"Test","suggestion":{"line":99,"path":"lib/a.dart","replacement":"x"}}',
    )).containsKey('suggestion'),
  );
  bool stale = false;
  try {
    await draft({...job, 'revision': 'old'}, api);
  } on StateError {
    stale = true;
  }
  check(stale);
  print('Review tests passed');
}
