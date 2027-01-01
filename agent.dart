import 'desktop/lib/retrieval/project_memory.dart';
import 'desktop/lib/delivery/delivery_support.dart';
import 'cli/delivery/worker_runtime.dart';
import 'desktop/lib/delivery/delivery.dart';
import 'cli/eval_command.dart' as evaluation;
import 'desktop/lib/knowledge/repair.dart';
import 'desktop/lib/knowledge/links.dart';
import 'desktop/lib/knowledge/changes.dart';
import 'desktop/lib/planning/capture.dart';
import 'desktop/lib/planning/journal.dart';
import 'desktop/lib/planning/planner.dart';
import 'desktop/lib/planning/agenda.dart';
import 'desktop/lib/prompts/prompt_batch.dart';
import 'desktop/lib/prompts/prompt_template.dart';
import 'desktop/lib/knowledge/knowledge.dart';
import 'cli/batch.dart';
import 'cli/workflow.dart';
import 'cli/deployment.dart';
import 'desktop/lib/chat/chat_profile.dart';
import 'cli/flutter_ai.dart';
import 'cli/github_app.dart';
import 'cli/jobs.dart';
import 'cli/sessions.dart';

import 'dart:io';
import 'dart:convert';

import 'desktop/lib/core/core.dart';
export 'desktop/lib/core/core.dart';

const containerBuild = bool.fromEnvironment('DAI_CONTAINER');
const version = "132.0.0-dev.1";
const help =
    '''
dai $version · dai --version
$deliveryHelp
$memoryHelp
$autoHelp
dai eval run|compare|replay|judge|blind|review|preflight|calibrate|benchmark|gate|promote · see dai eval --help
dai doctor [--json]  Check the Ollama connection and selected model
dai doctor --delivery [--json]  Inspect local delivery prerequisites
--context-turns 0..8  Previous pairs per request (default 8)
Chat: /context [0..8] previews the selected history locally.
--profile FILE  Load explicit JSON chat preferences
--plan       Preview chat tools as JSON without running a task
--read-only  Allow only time and text browsing, no session
--provider ollama|openai|claude|gemini --model NAME --stream
--rag ORDNER --plugin PLUGIN.dart --git --search TEXT
$sessionHelp
$stateHelp
$promptHelp
$batchPromptHelp
$knowledgeHelp
$agendaHelp
$repairHelp
$linksHelp
$changesHelp
$captureHelp
$journalHelp
$scheduleHelp
$workflowHelp
dai workflow suite DIRECTORY [--check] [--max-requests N]
dai workflow compare BASE.json CURRENT.json
dai workflow batch FILE INPUT.jsonl [--max-requests N]
dai workflow eval FILE CASES.jsonl [--check] [--max-requests N]
dai jobs add NAME MINUTEN AUFGABE | jobs list | jobs run | jobs health | jobs tick | jobs remove NAME
dai [Optionen] [Frage]
--dir ORDNER  --write  --model MODELL  --demo  --stdin
--session NAME  --skill DATEI.md  --team  --web
dai flutter skills|install|tools [ORDNER]
--flutter [--flutter-skill NAME] --dir ORDNER
dai app --help · GitHub App verbinden und Projekte auswählen
--github OWNER/REPO  --ssh user@host  --mcp DATEI.json
Chat: /undo reviews the last file edit for reversal. /reset löscht den Verlauf, /exit beendet den Chat.''';

Future<void> main(List<String> args) async {
  Mcp? mcp;
  try {
    if (args case ['memory', ...final rest]) {
      print(memoryCommand(rest));
      return;
    }
    if (args case ['delivery', 'auto', ...final rest]) {
      print(await autoCommand(rest));
      return;
    }
    if (args case ['delivery', ...final rest]) {
      print(deliveryCommand(rest));
      return;
    }
    if (args case ['eval', ...final rest]) {
      await evaluation.main(rest);
      return;
    }
    if (args.length == 1 && args.first == "--version") {
      print("dai $version");
      return;
    }
    if (args.isNotEmpty && args.first == 'doctor') {
      if (args.length >= 2 && args[1] == '--delivery') {
        if (args.length > 3 || (args.length == 3 && args.last != '--json'))
          throw FormatException('dai doctor --delivery [--json]');
        final report = await deliveryDoctor(
          ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']),
          Platform.environment['OLLAMA_MODEL'] ?? 'qwen3:4b',
        );
        print(
          args.length == 3
              ? jsonEncode(report)
              : const JsonEncoder.withIndent('  ').convert(report),
        );
        if (report['ready'] != true) exitCode = 1;
        return;
      }
      if (args.length > 2 || (args.length == 2 && args.last != '--json'))
        throw FormatException('dai doctor [--json]');
      final model = Platform.environment['OLLAMA_MODEL'] ?? 'qwen3:4b';
      final status = await checkOllama(
        ollamaOrigin(Platform.environment['DAI_OLLAMA_URL']),
        model,
      );
      print(
        args.length == 2
            ? jsonEncode({'model': model, 'status': status})
            : clean('Ollama · $model · $status'),
      );
      if (status != 'ready') exitCode = 1;
      return;
    }
    if (args case ['repair', ...final rest]) {
      print(repairCommand(rest));
      return;
    }
    if (args case ['links', ...final rest]) {
      print(linksCommand(rest));
      return;
    }
    if (args case ['changes', ...final rest]) {
      print(await changesCommand(rest));
      return;
    }
    if (args case ['capture', ...final rest]) {
      print(captureCommand(rest));
      return;
    }
    if (args case ['journal', ...final rest]) {
      print(journalCommand(rest));
      return;
    }
    if (args case ['schedule', ...final rest]) {
      final result = scheduleCommand(rest);
      stdout.write(result);
      if (!result.endsWith('\n')) stdout.writeln();
      return;
    }
    if (args case ['agenda', ...final rest]) {
      final result = agendaCommand(rest);
      stdout.write(result);
      if (!result.endsWith('\n')) stdout.writeln();
      return;
    }
    if (args case ['prompt', 'batch', ...final rest]) {
      print(await batchPromptCommand(rest));
      return;
    }
    if (args.isNotEmpty && args.first == 'prompt') {
      print(await promptCommand(args.sublist(1)));
      return;
    }
    if (args.isNotEmpty && args.first == 'kb') {
      print(await knowledgeCommand(args.sublist(1)));
      return;
    }
    if (args.isNotEmpty && args.first == 'workflow') {
      if (args case ['workflow', 'suite', final folder, ...final flags]) {
        final budget = takeBudget(flags);
        if (flags.isNotEmpty &&
            !(flags.length == 1 && flags.first == '--check'))
          throw FormatException(
            'Expected suite DIRECTORY [--check] [--max-requests N]',
          );
        final report = await evaluateSuite(
          folder,
          maxRequests: budget,
          checkOnly: flags.isNotEmpty,
        );
        print(jsonEncode(report));
        if (flags.isEmpty && report['total'] != report['passed']) exitCode = 1;
        return;
      }
      if (args case ['workflow', 'compare', final base, final current]) {
        final diff = compareReports(readReport(base), readReport(current));
        print(jsonEncode(diff));
        if ((diff['regressions'] as List).isNotEmpty) exitCode = 1;
        return;
      }
      if (args case [
        'workflow',
        'eval',
        final path,
        final rows,
        ...final flags,
      ]) {
        final budget = takeBudget(flags);
        if (flags.isNotEmpty &&
            !(flags.length == 1 && flags.first == '--check'))
          throw FormatException(
            'Expected workflow eval FILE CASES.jsonl [--check] [--max-requests N]',
          );
        final report = await evaluateWorkflow(
          path,
          rows,
          checkOnly: flags.isNotEmpty,
          maxRequests: budget,
        );
        print(jsonEncode(report));
        if (flags.isEmpty && report['total'] != report['passed']) exitCode = 1;
        return;
      }
      if (args case [
        'workflow',
        'batch',
        final path,
        final rows,
        ...final flags,
      ]) {
        final budget = takeBudget(flags);
        if (flags.isNotEmpty) throw FormatException('Invalid batch options.');
        if (!await batchCommand(path, rows, print, maxRequests: budget))
          exitCode = 1;
        return;
      }
      print(await workflowCommand(args.sublist(1)));
      return;
    }
    final home = Platform.environment['HOME']!;
    if (args.isNotEmpty && args.first == 'state') {
      print(stateCommand(home, args.sublist(1)));
      return;
    }
    if (args.isNotEmpty && args.first == 'sessions') {
      print(sessionCommand(home, args.sublist(1)));
      return;
    }
    if (args.isNotEmpty && args.first == 'jobs') {
      await Jobs(home).cli(args.skip(1).toList());
      return;
    }
    if (args.isNotEmpty && args.first == 'app') {
      await appCli(args.skip(1).toList());
      return;
    }
    if (args.isNotEmpty && args.first == 'flutter') {
      if (containerBuild && (args.length < 2 || args[1] != 'skills'))
        throw FormatException('Use the native CLI for Flutter tools.');
      await flutterCommand(args.skip(1).toList());
      return;
    }
    final opts = <String, String>{};
    var i = 0;
    while (i < args.length && args[i].startsWith('--')) {
      final key = args[i++];
      if (key == '--') break;
      if (key == '--help') {
        print(help);
        return;
      }
      if ([
        '--plan',
        '--read-only',
        '--write',
        '--team',
        '--web',
        '--demo',
        '--git',
        '--stream',
        '--flutter',
        '--stdin',
      ].contains(key)) {
        opts[key] = 'yes';
        continue;
      }
      if (![
            '--context-turns',
            '--profile',
            '--dir',
            '--model',
            '--session',
            '--flutter-skill',
            '--skill',
            '--github',
            '--ssh',
            '--mcp',
            '--rag',
            '--search',
            '--plugin',
            '--provider',
          ].contains(key) ||
          i >= args.length ||
          args[i].startsWith("--"))
        throw FormatException(help);
      if (key == '--profile' && opts.containsKey(key)) {
        throw FormatException('Select one profile.');
      }
      opts[key] = args[i++];
    }
    String? valid(String key, String regex) {
      final value = opts[key];
      if (value != null && !RegExp(regex).hasMatch(value))
        throw FormatException('Ungültig: $key');
      return value;
    }

    if (opts['--profile'] case final String path) {
      if (opts.containsKey('--demo') || opts.containsKey('--search')) {
        throw FormatException('Profiles apply to chat only.');
      }
      final profile = await ChatProfile.load(path);
      if (profile.readOnly) opts['--read-only'] = 'yes';
      if (profile.team) opts['--team'] = 'yes';
      if (profile.stream) opts['--stream'] = 'yes';
      if ((opts['--provider'] ?? 'ollama') == 'ollama' &&
          profile.model != null) {
        opts['--model'] ??= profile.model!;
      }
    }
    if (containerBuild) {
      for (final key in [
        '--flutter',
        '--mcp',
        '--plugin',
        '--git',
        '--github',
        '--ssh',
      ]) {
        if (opts.containsKey(key))
          throw FormatException('Use the native CLI for $key.');
      }
    }
    final preview = opts.containsKey('--plan');
    final readOnly = opts.containsKey('--read-only');
    if ((preview || readOnly) &&
        (opts.containsKey('--search') || opts.containsKey('--demo'))) {
      throw FormatException('Preview and read-only flags apply to chat only.');
    }
    if (readOnly) {
      for (final flag in [
        '--write',
        '--session',
        '--git',
        '--web',
        '--github',
        '--ssh',
        '--plugin',
        '--mcp',
        '--flutter',
      ]) {
        if (opts.containsKey(flag))
          throw FormatException('--read-only conflicts with $flag');
      }
    }
    if (preview || readOnly) {
      if (opts.containsKey('--plugin') && opts.containsKey('--mcp')) {
        throw FormatException('Select one external server.');
      }
      valid('--session', r'^[a-zA-Z0-9_-]{1,60}$');
    }
    if (opts['--search'] case final String query) {
      print(clean(Store(home).search(query).join('\n')));
      return;
    }
    final provider = opts['--provider'] ?? 'ollama';
    if (provider != 'ollama' &&
        (!providers.containsKey(provider) || !opts.containsKey('--model')))
      throw FormatException('Cloud-Provider und --model erforderlich.');
    final flutter = opts.containsKey('--flutter');
    if (flutter && (opts.containsKey('--mcp') || opts.containsKey('--plugin')))
      throw FormatException('Nur einen MCP-Server wählen.');
    final dir = opts['--dir'] ?? (flutter ? '.' : null);
    final root = dir == null ? null : Directory(dir).resolveSymbolicLinksSync();
    if (root != null && !Directory(root).existsSync())
      throw FormatException('Ordner fehlt.');
    if (root == null && opts.containsKey('--write'))
      throw FormatException('--write benötigt --dir');
    final agent =
        Agent(
            root,
            opts['--model'] ??
                Platform.environment['OLLAMA_MODEL'] ??
                'qwen3:4b',
            opts.containsKey('--write'),
          )
          ..processes = !readOnly && !containerBuild
          ..contextTurns = parseTurns(opts['--context-turns'] ?? '8')
          ..team = opts.containsKey('--team')
          ..web = opts.containsKey('--web')
          ..repo = valid('--github', r'^[\w-]+/[a-zA-Z0-9_][\w.-]*$')
          ..host = valid(
            '--ssh',
            r'^([a-zA-Z0-9_][\w.-]*@)?[a-zA-Z0-9][\w.-]*$',
          );
    agent.provider = provider;
    agent.git = opts.containsKey('--git');
    if (agent.git && root == null)
      throw FormatException('--git benötigt --dir');
    if (opts['--rag'] case final String rag) {
      if (!Directory(rag).existsSync())
        throw FormatException('Wissensordner fehlt.');
      agent.knowledge = Directory(rag).resolveSymbolicLinksSync();
    }
    if (preview) {
      if (root == null && opts.containsKey('--flutter-skill')) {
        throw FormatException('--flutter-skill requires --dir or --flutter');
      }
      print(
        jsonEncode({
          'schema': 1,
          'containerBuild': containerBuild,
          'profile': opts.containsKey('--profile'),
          'provider': provider,
          'model': agent.model,
          'readOnly': readOnly,
          'directory': root != null,
          'retrieval': agent.knowledge != null,
          'session': opts.containsKey('--session'),
          'contextTurns': agent.contextTurns,
          'team': agent.team,
          'stream': opts.containsKey('--stream'),
          'skills': [
            for (final flag in ['--skill', '--flutter-skill'])
              if (opts.containsKey(flag)) flag.substring(2),
          ],
          'tools': [for (final t in agent.tools) t['function']['name']],
          'pendingServers': [
            for (final flag in ['--flutter', '--plugin', '--mcp'])
              if (opts.containsKey(flag)) flag.substring(2),
          ],
        }),
      );
      return;
    }
    Future<void> answer(String task) async {
      if (opts.containsKey('--stream'))
        agent.onToken = (token) => stdout.write(clean(token));
      final result = await agent.run(task);
      print(agent.onToken == null ? clean(result) : '');
    }

    if (opts.containsKey('--demo')) {
      print(await agent.execute('local_time', {}));
      return;
    }
    if (opts['--session'] case final String name) {
      final session = Session(name, Platform.environment['HOME']!);
      agent.session = session;
      agent.history.addAll(session.load());
    }
    if (opts['--skill'] case final String file) {
      agent.skill = File(file).readAsStringSync();
    }
    if (opts['--flutter-skill'] case final String name) {
      if (root == null)
        throw FormatException('--dir oder --flutter erforderlich');
      agent.skill += '\n${readSkill(root, name)}';
    }
    if (flutter) {
      mcp = await dartServer(root!);
      agent.mcp = mcp;
    }
    if ((opts['--mcp'] ?? opts['--plugin']) case final String file) {
      final cfg = opts.containsKey('--plugin')
          ? <String, dynamic>{
              'command': 'dart',
              'args': <String>[File(file).resolveSymbolicLinksSync()],
            }
          : jsonDecode(File(file).readAsStringSync()) as Json;
      final exe = cfg['command'] as String;
      final params = (cfg['args'] as List).cast<String>();
      if (!approve(
        'Externes Programm mit Benutzerrechten starten ${jsonEncode([exe, ...params])}',
      ))
        return;
      mcp = Mcp(await Process.start(exe, params));
      await mcp.init().timeout(const Duration(seconds: 15));
      agent.mcp = mcp;
    }
    stderr.writeln(
      clean(
        '${agent.model} · ${root ?? "kein Ordner"} · ${agent.tools.length} Werkzeuge',
      ),
    );
    if (opts.containsKey("--stdin")) {
      final prompt = await utf8.decoder.bind(stdin).join();
      if (prompt.trim().isNotEmpty) await answer(prompt);
      return;
    }
    if (i < args.length) {
      await answer(args.skip(i).join(' '));
      return;
    }
    print('Chat gestartet. /undo · /reset · /exit');
    while (true) {
      stdout.write('Du > ');
      final task = stdin.readLineSync()?.trim();
      if (task == null || task == '/exit') break;
      if (task == '/context' || task.startsWith('/context ')) {
        try {
          if (task != '/context')
            agent.contextTurns = parseTurns(task.substring(9).trim());
          print(previewContext(agent));
        } on FormatException catch (e) {
          stderr.writeln(e.message);
        }
        continue;
      }
      if (task == '/undo') {
        print(await agent.undoLastEdit());
        continue;
      }
      if (task == '/reset') {
        agent.forgetEdits();
        agent.history.clear();
        await agent.session?.save([]);
        print('Verlauf gelöscht.');
        continue;
      }
      if (task.isNotEmpty) await answer(task);
    }
  } catch (e) {
    stderr.writeln(clean('Fehler: $e'));
    if (e is SocketException)
      stderr.writeln('Check the model connection with dai doctor.');
    exitCode = 1;
  } finally {
    mcp?.close();
  }
}
