import '../../cli/github_app.dart';

void expect(bool ok) {
  if (!ok) throw StateError('Test fehlgeschlagen');
}

Future<void> main() async {
  final delays = <int>[];
  final paths = <String>[];
  bool removed = false, revoked = false;
  int loginAttempts = 0;
  const token = 'memory-only';
  final app = GithubApp(
    'client',
    wait: (dur) async {
      delays.add(dur.inSeconds);
    },
    request: (path, fields, access) async {
      paths.add(path);
      if (path == '/login/device/code') {
        expect(fields?['client_id'] == 'client' && access == null);
        return {
          'user_code': 'ABCD-EFGH',
          'device_code': 'device',
          'expires_in': 900,
          'interval': 5,
        };
      }
      if (path == '/login/oauth/access_token') {
        expect(fields?['device_code'] == 'device' && access == null);
        return switch (loginAttempts++) {
          0 => {'error': 'authorization_pending'},
          1 => {'error': 'slow_down', 'interval': 10},
          _ => {'access_token': token},
        };
      }
      expect(access == token && fields == null);
      if (revoked) throw StateError('GitHub HTTP 401');
      if (removed) return {'installations': []};
      if (path.startsWith('/user/installations?'))
        return {
          'installations': [
            {'id': 1},
            {'id': 2, 'suspended_at': 'yesterday'},
          ],
        };
      if (path.startsWith('/user/installations/1/repositories?'))
        return {
          'total_count': 101,
          'repositories': path.endsWith('page=1')
              ? [
                  for (int i = 0; i < 100; i++) {'full_name': 'org/test$i'},
                ]
              : [
                  {'full_name': 'org/project'},
                ],
        };
      if (path.contains('/issues?'))
        return [
          {'number': 1, 'title': 'Task', 'html_url': 'https://example.org/1'},
          {'number': 2, 'pull_request': {}},
        ];
      if (path.contains('/pulls?'))
        return [
          {'number': 2, 'title': 'Change', 'html_url': 'https://example.org/2'},
        ];
      throw StateError('Unerwarteter Aufruf $path');
    },
  );
  expect(await app.login((c) => expect(c == 'ABCD-EFGH')) == token);
  expect(delays.join(',') == '5,5,10');
  final repos = await app.repositories(token);
  expect(repos.length == 101 && repos.contains('org/project'));
  final rows = await app.overview(token, repos, 'org/project');
  expect(rows.length == 2 && rows.last['kind'] == 'PR');
  final before = paths.length;
  var blocked = false;
  try {
    await app.overview(token, repos, 'outside/private');
  } on StateError {
    blocked = true;
  }
  expect(blocked && paths.length == before);
  for (final expired in [false, true]) {
    removed = true;
    revoked = expired;
    bool refused = false;
    final start = paths.length;
    try {
      await app.overview(token, repos, 'org/project');
    } on StateError {
      refused = true;
    }
    expect(
      refused &&
          paths.length == start + 1 &&
          paths.last.startsWith('/user/installations?'),
    );
  }
  for (final reason in ['access_denied', 'expired_token', 'unexpected']) {
    final denied = GithubApp(
      'client',
      wait: (_) async {},
      request: (path, _, _) async => path.endsWith('device/code')
          ? {'user_code': 'ABC', 'device_code': 'hidden', 'expires_in': 60}
          : {'error': reason},
    );
    bool rejected = false;
    try {
      await denied.login((_) {});
    } on StateError {
      rejected = true;
    }
    expect(rejected);
  }
  final link = registration('https://example.org');
  expect(
    link.host == 'github.com' &&
        link.queryParameters['public'] == 'false' &&
        link.queryParameters['issues'] == 'read' &&
        !link.queryParameters.containsValue('write'),
  );
  print('GitHub App tests passed.');
}
