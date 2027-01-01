import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/core.dart';

typedef Exchange = Future<dynamic> Function(
  String path,
  Map<String, String>? fields,
  String? token,
);

Future<dynamic> exchange(
  String path,
  Map<String, String>? fields,
  String? token,
) async {
  final login = fields != null;
  final uri = Uri.parse(
    'https://${login ? "github.com" : "api.github.com"}$path',
  );
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final req = await client.openUrl(login ? 'POST' : 'GET', uri);
    req.followRedirects = false;
    req.headers.set('Accept', 'application/json');
    req.headers.set('User-Agent', 'dai-github-app');
    if (login) {
      req.headers.set('Content-Type', 'application/x-www-form-urlencoded');
      req.write(Uri(queryParameters: fields).query);
    } else {
      req.headers.set('Authorization', 'Bearer $token');
    }
    final response = await req.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != 200)
      throw StateError(
        'GitHub HTTP ${response.statusCode}. App-Berechtigungen und Anmeldung prüfen.',
      );
    return jsonDecode(
      await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 30)),
    );
  } finally {
    client.close(force: true);
  }
}

class GithubApp {
  final String clientId;
  final Exchange request;
  final Future<void> Function(Duration) wait;
  GithubApp(
    this.clientId, {
    this.request = exchange,
    this.wait = Future<void>.delayed,
  });

  Future<String> login(
    void Function(String) showCode, {
    bool Function()? cancelled,
  }) async {
    if (!RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(clientId))
      throw FormatException('DAI_APP_CLIENT_ID fehlt oder ist ungültig.');
    final flow = await request('/login/device/code', {
      'client_id': clientId,
    }, null);
    if (flow['user_code'] is! String || flow['device_code'] is! String)
      throw StateError(
        'Device Flow in der GitHub App aktivieren und Client-ID prüfen.',
      );
    showCode(flow['user_code']);
    final end = DateTime.now().add(Duration(seconds: flow['expires_in']));
    int interval = flow['interval'] ?? 5;
    while (DateTime.now().isBefore(end)) {
      await wait(Duration(seconds: interval));
      if (cancelled?.call() == true) throw StateError("Abgebrochen");
      if (!DateTime.now().isBefore(end)) break;
      final grant = await request('/login/oauth/access_token', {
        'client_id': clientId,
        'device_code': flow['device_code'],
        'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
      }, null);
      if (grant['access_token'] case final String token) return token;
      switch (grant['error']) {
        case 'authorization_pending':
          continue;
        case 'slow_down':
          interval += 5;
          if (grant['interval'] is int && grant['interval'] > interval)
            interval = grant['interval'];
          continue;
        case 'access_denied':
          throw StateError('Anmeldung abgelehnt.');
        case 'expired_token':
          throw StateError('Anmeldecode abgelaufen.');
        default:
          throw StateError('Anmeldung fehlgeschlagen. Prüfe den Device Flow.');
      }
    }
    throw StateError('Anmeldecode abgelaufen.');
  }

  Stream<Json> pages(String path, String key, String token) async* {
    for (int page = 1; ; page++) {
      final data = await request('$path?per_page=100&page=$page', null, token);
      final rows = data[key] as List;
      for (final item in rows) {
        yield item as Json;
      }
      if (rows.length < 100 ||
          (data['total_count'] is int && page * 100 >= data['total_count']))
        break;
    }
  }

  Future<List<String>> repositories(String token) async {
    final names = <String>{};
    await for (final app in pages(
      '/user/installations',
      'installations',
      token,
    )) {
      if (app['suspended_at'] != null) continue;
      final id = app['id'] as int;
      await for (final repo in pages(
        '/user/installations/$id/repositories',
        'repositories',
        token,
      )) {
        final name = repo['full_name'] as String;
        if (RegExp(r'^[\w-]+/[A-Za-z0-9_.-]+$').hasMatch(name)) names.add(name);
      }
    }
    return names.toList()..sort();
  }

  Future<List<Json>> overview(
    String token,
    List<String> allowed,
    String name,
  ) async {
    // The selection may outlive the installation or its repository grant.
    if (!allowed.contains(name) || !(await repositories(token)).contains(name))
      throw StateError(
        'Repository ist nicht für diese Installation freigegeben.',
      );
    final result = <Json>[];
    for (final kind in ['issues', 'pulls']) {
      final rows = await request(
        '/repos/$name/$kind?state=open&per_page=20',
        null,
        token,
      ) as List;
      for (final item in rows) {
        if (kind == 'issues' && item['pull_request'] != null) continue;
        result.add({
          'kind': kind == 'issues' ? 'Issue' : 'PR',
          'number': item['number'],
          'title': item['title'],
          'url': item['html_url'],
        });
      }
    }
    return result;
  }
}
