import 'package:dai_desktop/github/github_client.dart';
import 'package:dai_desktop/github/projects.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('device login selects repository, reads titles and disconnects', (
    t,
  ) async {
    bool removed = false;
    final app = GithubApp(
      'test',
      wait: (_) async {},
      request: (path, _, token) async {
        if (path.endsWith('/code'))
          return {
            'user_code': 'code',
            'device_code': 'challenge',
            'expires_in': 900,
          };
        if (path.endsWith('access_token')) return {'access_token': 'temporary'};
        expect(token, 'temporary');
        if (removed) {
          expect(path, startsWith('/user/installations?'));
          return {'installations': []};
        }
        if (path.startsWith('/user/installations?'))
          return {
            'installations': [
              {'id': 7},
            ],
          };
        if (path.startsWith('/user/installations/7/'))
          return {
            'repositories': [
              {'full_name': 'org/project'},
            ],
          };
        if (path.contains('/issues?'))
          return [
            {
              'number': 1,
              'title': 'Documentation',
              'html_url': 'https://example.org',
            },
          ];
        return [];
      },
    );
    await t.pumpWidget(MaterialApp(home: Projects(client: app)));
    await t.tap(find.text('Mit GitHub verbinden'));
    await t.pumpAndSettle();
    await t.tap(find.text('org/project'));
    await t.pumpAndSettle();
    expect(find.text('Documentation'), findsOneWidget);
    await t.tap(find.text('Trennen'));
    await t.pumpAndSettle();
    expect(find.text('Mit GitHub verbinden'), findsOneWidget);
    await t.tap(find.text('Mit GitHub verbinden'));
    await t.pumpAndSettle();
    removed = true;
    await t.tap(find.text('org/project'));
    await t.pumpAndSettle();
    expect(find.text('Mit GitHub verbinden'), findsOneWidget);
    expect(find.text('org/project'), findsNothing);
    expect(find.text('Documentation'), findsNothing);
  });
}
