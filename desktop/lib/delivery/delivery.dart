import 'dart:convert';
import 'dart:io';

import 'prp.dart';

const deliveryHelp = '''dai delivery init DRAFT
dai delivery prp PLAN.json
dai delivery next FILE
dai delivery ready FILE
dai delivery record FILE ID ACTION ACTOR EVIDENCE
Actions: start, red, green, refactor, request-changes, pass, approve
Record prints the updated JSON. Save to a different file.''';

typedef _Map = Map<String, dynamic>;
const _limit = 65536;

Never _invalid(String message) => throw FormatException(message);

String _field(dynamic value, {bool id = false}) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.length > 2000 ||
      (id && !RegExp(r'^[a-z][a-z0-9_-]{0,39}$').hasMatch(value))) {
    _invalid('Expected a nonblank field or a lowercase identifier.');
  }
  return value.trim();
}

class _Issue {
  final _Map spec;
  final List<String> needs;
  final int priority;
  String phase = 'start';
  String? author;
  String? reviewer;
  final history = <_Map>[];

  _Issue(this.spec, this.needs, this.priority);

  void apply(_Map event) {
    final actor = _field(event['actor'], id: true);
    final action = event['action'];
    final evidence = _field(event['evidence']);
    if (event.length != 4 ||
        actor != event['actor'] ||
        evidence != event['evidence'] ||
        !(phase == 'review'
            ? action == 'pass' || action == 'request-changes'
            : action == phase)) {
      _invalid('Expected $phase for ${spec['id']}.');
    }
    switch (phase) {
      case 'start':
        author = actor;
        phase = 'red';
      case 'red':
      case 'green':
      case 'refactor':
        if (actor != author) _invalid('Expected the assigned implementer.');
        phase = switch (phase) {
          'red' => 'green',
          'green' => 'refactor',
          _ => 'review',
        };
      case 'review':
        if (actor == author) _invalid('Independent reviewer required.');
        reviewer = actor;
        phase = action == 'pass' ? 'approve' : 'red';
      case 'approve':
        if (actor == author || actor == reviewer) {
          _invalid('Use a separate release owner.');
        }
        phase = 'done';
      default:
        _invalid('Issue already complete.');
    }
    history.add(event);
  }
}

String deliveryCommand(List<String> args) {
  if (args.length == 1 && args.first == '--help') return deliveryHelp;
  final readyOnly = args.length == 2 && args.first == "ready";
  final prp = args.length == 2 && args.first == 'prp';
  final init = prp || (args.length == 2 && args.first == 'init');
  final record = args.length == 6 && args.first == 'record';
  if (!readyOnly &&
      !record &&
      !init &&
      !(args.length == 2 && args.first == 'next')) {
    _invalid(deliveryHelp);
  }
  final path = args[1];
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    _invalid('Expected a regular queue file.');
  }
  final file = File(path).openSync();
  late final dynamic data;
  try {
    final bytes = file.readSync(_limit + 1);
    if (bytes.length > _limit) _invalid('Queue exceeds 64 KiB.');
    final decoded = jsonDecode(utf8.decode(bytes));
    data = prp ? compilePrp(decoded) : decoded;
  } finally {
    file.closeSync();
  }
  if (data is! _Map ||
      data.length != 3 ||
      data['schema'] is! int ||
      data['schema'] != 1 ||
      data['issues'] is! List ||
      data['events'] is! List) {
    _invalid('Expected queue schema 1 with issues and events.');
  }
  final issues = <String, _Issue>{};
  for (final row in data['issues'] as List) {
    if (row is! _Map ||
        row.length != (row.containsKey('prp') ? 6 : 5) ||
        row['needs'] is! List ||
        row['priority'] is! int ||
        row['priority'] < 1 ||
        row['priority'] > 5) {
      _invalid('Invalid issue fields or priority.');
    }
    if (row.containsKey('prp')) validatePrp(row['prp']);
    final id = _field(row['id'], id: true);
    _field(row['title']);
    _field(row['acceptance']);
    final needs = row['needs'] as List;
    if (id != row['id'] ||
        issues.containsKey(id) ||
        needs.any((key) => !issues.containsKey(key)) ||
        needs.toSet().length != needs.length) {
      _invalid('Use unique IDs and distinct dependencies on earlier issues.');
    }
    issues[id] = _Issue(row, needs.cast<String>(), row['priority']);
  }
  if (issues.isEmpty || issues.length > 32)
    _invalid('Expected 1 to 32 issues.');
  final events = data['events'] as List;
  if (init && events.isNotEmpty) _invalid('Drafts must have empty events.');
  if (record) {
    events.add({
      'id': args[2],
      'action': args[3],
      'actor': args[4],
      'evidence': args[5],
    });
  }
  bool ready(_Issue issue) =>
      issue.needs.every((id) => issues[id]!.phase == 'done');
  for (final event in events) {
    if (event is! _Map) _invalid('Invalid event.');
    final issue = issues[event['id']];
    if (issue == null || !ready(issue)) _invalid('Unknown or blocked issue.');
    issue.apply(event);
  }
  if (record || init) {
    final output = jsonEncode(data);
    if (utf8.encode(output).length + 1 > _limit)
      _invalid('Queue exceeds 64 KiB.');
    return output;
  }
  if (readyOnly) {
    return jsonEncode([
      for (var priority = 1; priority <= 5; priority++)
        for (final issue in issues.values)
          if (issue.priority == priority &&
              issue.phase == "start" &&
              ready(issue))
            issue.spec,
    ]);
  }
  _Issue? next;
  for (final issue in issues.values) {
    if (issue.phase == 'done' || !ready(issue)) continue;
    if (next == null || issue.priority < next.priority) next = issue;
  }
  return jsonEncode(
    next == null
        ? {'phase': 'done'}
        : {'phase': next.phase, 'issue': next.spec, 'history': next.history},
  );
}
