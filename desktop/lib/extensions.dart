part of 'core.dart';

String limit(String s) =>
    s.length > 16000 ? '${s.substring(0, 16000)} [gekürzt]' : s;

Future<String> command(String exe, List<String> args, {String? cwd}) async {
  final p = await Process.start(exe, args, workingDirectory: cwd);
  await p.stdin.close();
  final timer = Timer(
    const Duration(seconds: 40),
    () => p.kill(ProcessSignal.sigkill),
  );
  Future<String> drain(Stream<List<int>> stream) async {
    final b = StringBuffer();
    await for (final s in stream.transform(
      const Utf8Decoder(allowMalformed: true),
    )) {
      if (b.length < 17000) b.write(s);
    }
    return limit(b.toString());
  }

  try {
    final out = await Future.wait([drain(p.stdout), drain(p.stderr)]);
    return 'Exit ${await p.exitCode}\n${out.join("\n")}';
  } finally {
    timer.cancel();
  }
}

class Mcp {
  final Process process;
  late final StreamIterator<String> lines;
  final Map<String, String> names = {};
  final List<Json> definitions = [];
  int id = 0;
  final String? root;
  Mcp(this.process, {this.root}) {
    lines = StreamIterator(
      process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    process.stderr.drain<void>();
  }
  Future<Json> send(String method, Json params) async {
    final key = ++id;
    process.stdin.writeln(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': key,
        'method': method,
        'params': params,
      }),
    );
    while (await lines.moveNext()) {
      final msg = jsonDecode(lines.current) as Json;
      if (msg.containsKey('method')) {
        if (msg.containsKey('id')) {
          final method = msg['method'];
          process.stdin.writeln(
            jsonEncode({
              'jsonrpc': '2.0',
              'id': msg['id'],
              if (method == 'roots/list' && root != null)
                'result': {
                  'roots': [
                    {'uri': Directory(root!).uri.toString(), 'name': 'project'},
                  ],
                }
              else if (method == 'ping')
                'result': {}
              else
                'error': {'code': -32601, 'message': 'Unsupported method'},
            }),
          );
        }
        continue;
      }
      if (msg['id'] != key) continue;
      if (msg.containsKey('error')) throw StateError(jsonEncode(msg['error']));
      return msg['result'] as Json;
    }
    throw StateError('MCP beendet.');
  }

  Future<void> init() async {
    final info = await send('initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': {
        if (root != null) 'roots': {'listChanged': false},
      },
      'clientInfo': {'name': 'dai', 'version': '4.0'},
    });
    if (![
      '2025-11-25',
      '2025-06-18',
      '2025-03-26',
      '2024-11-05',
    ].contains(info['protocolVersion']))
      throw StateError('MCP-Version nicht unterstützt');
    process.stdin.writeln(
      jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
    );
    final data = await send('tools/list', {});
    for (final t in data['tools']) {
      final alias = 'mcp_${names.length}';
      names[alias] = t['name'];
      definitions.add({
        'type': 'function',
        'function': {
          'name': alias,
          'description': '${t["name"]} ${t["description"] ?? ""}',
          'parameters': t['inputSchema'],
        },
      });
    }
  }

  void close() {
    lines.cancel();
    process.stdin.close();
    process.kill();
  }
}

extension Extras on Agent {
  List<Json> get extraTools => [
    if (git && root != null)
      tool(
        'git_change',
        'branch erstellt Branch, commit nur vorgemerkte Dateien, pr öffnet PR für bereits gepushten Branch. value = Name, Nachricht oder Titel.',
        ['action', 'value'],
      ),
    if (processes && root != null)
      tool(
        'read_pdf',
        'Lies bis zu fünf PDF-Seiten ab Seite start (Zahl als String).',
        ['path', 'start'],
      ),
    if (web)
      tool('web_search', 'Suche mit Brave. Zitiere die URLs.', ['query']),
    if (repo != null)
      tool(
        'github',
        'Lies issues, prs oder commits des konfigurierten Repos.',
        ['action'],
      ),
    if (host != null)
      tool(
        'ssh_status',
        'Systemstatus über SSH. action ist uptime, disk oder memory.',
        ['action'],
      ),
    ...?mcp?.definitions,
  ];
  Future<String> extra(String name, Json a) async {
    if (name == 'git_change') return changeGit(a);
    if (name == 'read_pdf') {
      final path = a['path'];
      final start = int.tryParse('${a["start"] ?? 1}') ?? 0;
      if (path is! String ||
          !path.toLowerCase().endsWith('.pdf') ||
          start < 1 ||
          start > 100000)
        return 'PDF-Pfad und Startseite prüfen.';
      final full = resolve(path);
      if (full == null ||
          !File(full).existsSync() ||
          File(full).lengthSync() > 30000000)
        return 'PDF fehlt, gesperrt oder zu groß.';
      return command('pdftotext', [
        '-f',
        '$start',
        '-l',
        '${start + 4}',
        '-enc',
        'UTF-8',
        full,
        '-',
      ]);
    }
    if (name == 'web_search') {
      final q = a['query'];
      final key = Platform.environment['BRAVE_SEARCH_API_KEY'];
      if (key == null) return 'BRAVE_SEARCH_API_KEY fehlt.';
      if (q is! String ||
          q.length > 400 ||
          !await confirm('Brave-Suche ${jsonEncode(q)}'))
        return 'Abgelehnt.';
      final client = HttpClient();
      try {
        final req = await client.getUrl(
          Uri.https('api.search.brave.com', '/res/v1/web/search', {
            'q': q,
            'count': '5',
          }),
        );
        req.followRedirects = false;
        req.headers.set('X-Subscription-Token', key);
        final res = await req.close();
        if (res.statusCode != 200) return 'Brave HTTP ${res.statusCode}';
        final data = jsonDecode(await utf8.decoder.bind(res).join());
        return limit(
          jsonEncode([
            for (final r in data['web']?['results'] ?? [])
              {
                'title': r['title'],
                'url': r['url'],
                'description': r['description'],
              },
          ]),
        );
      } finally {
        client.close(force: true);
      }
    }
    if (name == 'github') {
      final args = <String, List<String>>{
        'issues': ['issue', 'list', '-R', repo!, '--limit', '20'],
        'prs': ['pr', 'list', '-R', repo!, '--limit', '20'],
        'commits': [
          'api',
          'repos/$repo/commits?per_page=10',
          '--jq',
          r'.[] | [.sha,.commit.message] | @tsv',
        ],
      }[a['action']];
      if (args == null) return 'Gesperrt.';
      if (!await confirm('GitHub $repo ${a["action"]} lesen'))
        return 'Abgelehnt.';
      return command('gh', args);
    }
    if (name == 'ssh_status') {
      final cmd = {
        'uptime': 'uptime',
        'disk': 'df -h',
        'memory': 'free -h',
      }[a['action']];
      if (cmd == null) return 'Gesperrt.';
      if (!await confirm('SSH $host · $cmd')) return 'Abgelehnt.';
      return command('ssh', [
        '-oBatchMode=yes',
        '-oStrictHostKeyChecking=yes',
        '-oConnectTimeout=8',
        host!,
        cmd,
      ]);
    }
    final real = mcp?.names[name];
    if (real == null) return 'Gesperrt.';
    if (!await confirm('MCP ${jsonEncode(real)} ${jsonEncode(a)}'))
      return 'Abgelehnt.';
    return limit(
      jsonEncode(
        await mcp!
            .send('tools/call', {'name': real, 'arguments': a})
            .timeout(const Duration(seconds: 30)),
      ),
    );
  }
}

extension GitActions on Agent {
  Future<String> changeGit(Json a) async {
    final action = a['action'], value = a['value'];
    if (value is! String ||
        value.startsWith('-') ||
        value.trim().isEmpty ||
        value.contains('\x00'))
      return 'Ungültig';
    final args = switch (action) {
      'branch' => ['git', 'switch', '-c', value],
      'commit' => ['git', 'commit', '-m', value],
      'pr' => [
        'gh',
        'pr',
        'create',
        '--title',
        value,
        '--body',
        'PR mit dai erstellt.',
      ],
      _ => <String>[],
    };
    if (args.isEmpty) return 'Gesperrt.';
    final status = await command('git', [
      'status',
      '--short',
      '--branch',
    ], cwd: root);
    if (!status.startsWith('Exit 0\n')) return status;
    if (action == 'pr') {
      final branch = await command('git', [
        'branch',
        '--show-current',
      ], cwd: root);
      final ref = branch.split('\n')[1].trim();
      if (ref.isEmpty || ref.startsWith('-')) return 'Kein Branch.';
      args.addAll(['--head', ref]);
    }
    final remote = action == 'pr'
        ? await command('gh', [
            'repo',
            'view',
            '--json',
            'nameWithOwner',
          ], cwd: root)
        : '';
    if (!await confirm('$root\n$status\n$remote\n${jsonEncode(args)}'))
      return 'Abgelehnt.';
    return command(args.first, args.skip(1).toList(), cwd: root);
  }
}
