import 'dart:io';

import '../../desktop/lib/github/github_client.dart';
import '../../desktop/lib/core/core.dart' show clean;

/// Check only. The operator controls the disposable installation in GitHub.
Future<void> verifyRevocation(
  GithubApp app,
  String token,
  String repo,
  void Function(String) pause,
) async {
  final before = await app.repositories(token);
  if (!before.contains(repo))
    throw StateError('Test repository must be accessible first.');
  pause('Remove the test repository from the private installation.');
  if ((await app.repositories(token)).contains(repo))
    throw StateError('Access still present.');
  pause('Revoke the test user authorization separately in GitHub.');
  try {
    await app.repositories(token);
  } on StateError catch (e) {
    if (e.message.startsWith('GitHub HTTP 401.')) return;
    rethrow;
  }
  throw StateError('The original token still works.');
}

Future<void> main(List<String> args) async {
  if (!stdin.hasTerminal ||
      !stderr.hasTerminal ||
      args.length != 1 ||
      args.single != '--live') {
    stderr.writeln(
      'Use dart tool/checks/check_revocation.dart --live in a private terminal with a disposable installation.',
    );
    exitCode = 64;
    return;
  }
  try {
    final app = GithubApp(Platform.environment['DAI_APP_CLIENT_ID'] ?? '');
    stderr.write('Disposable test repository (OWNER/REPO) > ');
    final repo = stdin.readLineSync()?.trim() ?? '';
    if (repo.isEmpty) throw StateError('Missing repository.');
    final token = await app.login(
      (code) => stderr.writeln(
        clean(
          'Verify the test app at https://github.com/login/device and enter $code',
        ),
      ),
    );
    await verifyRevocation(app, token, repo, (step) {
      stderr.write('$step Type done to verify > ');
      if (stdin.readLineSync() != 'done') throw StateError('Cancelled.');
    });
    print('Repository removed and original authorization rejected.');
  } catch (_) {
    stderr.writeln(
      'Live pilot incomplete. Check the client ID, test grants and connectivity.',
    );
    exitCode = 1;
  }
}
