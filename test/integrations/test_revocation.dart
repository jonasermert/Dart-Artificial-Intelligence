import '../../desktop/lib/github/github_client.dart';
import '../../tool/checks/check_revocation.dart';

Future<void> main() async {
  for (final mode in ['pass', 'missing', 'retained', 'valid', 'outage']) {
    int stage = 0;
    final app = GithubApp(
      'test',
      request: (path, fields, access) async {
        if (stage == 2 && mode != 'valid')
          throw StateError(
            mode == 'outage'
                ? 'GitHub HTTP 503.'
                : 'GitHub HTTP 401. Access denied',
          );
        if (path.startsWith('/user/installations?')) {
          return {
            'installations': [
              if (mode != 'missing' && (stage == 0 || mode == 'retained'))
                {'id': 1},
            ],
          };
        }
        return {
          'repositories': [
            {'full_name': 'org/test'},
          ],
        };
      },
    );
    bool passed = false;
    try {
      await verifyRevocation(app, 'fake', 'org/test', (_) => stage++);
      passed = true;
    } on StateError {
      /* expected negative fixture */
    }
    if (passed != (mode == 'pass'))
      throw StateError('Pilot result mismatch for $mode');
  }
  print('Revocation pilot fixtures passed.');
}
