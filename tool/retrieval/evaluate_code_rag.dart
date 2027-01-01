import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../desktop/lib/delivery/autonomous.dart';
import '../../desktop/lib/retrieval/code_rag.dart';

/// Compare the first search with graph expansion and scripted refinements.
/// Exit 1 for a quality regression, 2 for an invalid input.
Future<void> main(List<String> args) async {
  try {
    if (args.length > 1)
      throw FormatException('Expected one optional dataset path.');
    final file = File(args.isEmpty ? 'examples/rag/golden.json' : args.single);
    final data = jsonDecode(file.readAsStringSync()) as Packet;
    final files = (data['files'] as Map).cast<String, String>();
    if (files.isEmpty) throw FormatException('Empty corpus.');
    final index = CodeIndex(files, package: data['package'] as String?);
    final baseline = _Metrics(), graph = _Metrics(), agent = _Metrics();
    final rows = <Packet>[];
    final seen = <String>{};
    for (final row in (data['cases'] as List).cast<Packet>()) {
      final q = (row['query'] as String).trim();
      final follow = row['followUp'] as String?;
      final labels = (row['expected'] as List).cast<String>();
      final expected = labels.toSet();
      if (q.isEmpty ||
          !seen.add(q) ||
          expected.length != labels.length ||
          !expected.every(files.containsKey) ||
          (follow != null && (follow.trim().isEmpty || follow.length > 200))) {
        throw FormatException('Invalid case at index ${rows.length}.');
      }
      baseline.add(index.search([q], graph: false), expected);
      graph.add(index.search([q]), expected);
      var turns = 0;
      final evidence = await index.retrieve({'title': q, 'acceptance': ''}, (
        role,
        input,
      ) async {
        turns++;
        return {'content': turns == 1 ? follow ?? '' : ''};
      });
      final hits = evidence.map((e) => e['path'] as String).take(3).toList();
      agent.add(hits, expected);
      rows.add({
        'query': q,
        'top3': hits,
        'missed': expected.difference(hits.toSet()).toList(),
        'requests': turns,
      });
    }
    if (agent.positive == 0 || agent.negative == 0)
      throw FormatException('Include both answerable and unanswerable cases.');
    final passed =
        agent.recall / agent.positive >= .9 &&
        agent.rr / agent.positive >= .8 &&
        agent.falseHits == 0;
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'hybrid': baseline.report,
        'graph': graph.report,
        'scriptedAgent': agent.report,
        'passed': passed,
        'cases': rows,
      }),
    );
    if (!passed) exitCode = 1;
  } catch (e) {
    stderr.writeln('Invalid retrieval evaluation: $e');
    exitCode = 2;
  }
}

class _Metrics {
  int positive = 0, negative = 0, falseHits = 0;
  double recall = 0, rr = 0, precision = 0;
  void add(List<String> ranked, Set<String> expected) {
    final hits = ranked.take(3).toList();
    if (expected.isEmpty) {
      negative++;
      if (hits.isNotEmpty) falseHits++;
      return;
    }
    positive++;
    final count = hits.where(expected.contains).length;
    recall += count / expected.length;
    precision += count / max(1, hits.length);
    final first = hits.indexWhere(expected.contains);
    if (first >= 0) rr += 1 / (first + 1);
  }

  Packet get report => {
    'answerable': positive,
    'unanswerable': negative,
    'recall@3': recall / positive,
    'returnedPrecision@3': precision / positive,
    'mrr@3': rr / positive,
    'falseHits': falseHits,
  };
}
