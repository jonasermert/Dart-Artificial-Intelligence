import 'dart:convert';
import 'dart:io';

void check(bool value, String context) {
  if (!value) throw StateError(context);
}

void main(List<String> executable) {
  if (executable.isEmpty) {
    throw ArgumentError('Pass a compiled agent or dart and agent.dart.');
  }
  final root = Directory.systemTemp.createTempSync('collection-workflow-');
  var calls = 0;
  try {
    Directory folder(String name) =>
        Directory('${root.path}/$name')..createSync();
    void put(Directory dir, String name, String text) =>
        File('${dir.path}/$name').writeAsStringSync(text);
    void manifest(Directory dir, List<String> names) =>
        put(dir, 'sources.json', jsonEncode({'schema': 1, 'files': names}));
    String run(List<String> args, {bool invalid = false}) {
      calls++;
      final result = Process.runSync(executable.first, [
        ...executable.skip(1),
        'kb',
        ...args,
      ]);
      if (invalid) {
        check(
          result.exitCode != 0 &&
              (result.stdout as String).trim().isEmpty &&
              (result.stderr as String).trim().isNotEmpty &&
              !(result.stderr as String).contains(root.path) &&
              !(result.stderr as String).contains('private-sentinel'),
          'Rejected command ${args.first}',
        );
        return result.stderr as String;
      }
      check(
        result.exitCode == 0 && (result.stderr as String).isEmpty,
        'Command failed: ${args.first}',
      );
      return result.stdout as String;
    }

    Map<String, dynamic> json(List<String> args) =>
        jsonDecode(run(args)) as Map<String, dynamic>;

    final original = folder('original'), changed = folder('changed');
    const names = [
      'right.md',
      'left.md',
      'bridge.md',
      'short.txt',
      'unrelated.rst',
      'repeat.md',
    ];
    const first = 'ÜBER den See', second = 'مرحبا يا عالم';
    manifest(original, names);
    manifest(changed, names.reversed.toList());
    for (final dir in [original, changed]) {
      put(dir, 'left.md', first);
      put(dir, 'right.md', second);
      put(dir, 'bridge.md', '$first\n$second');
      put(dir, 'short.txt', '你好');
      put(dir, 'unrelated.rst', 'добрый день всем');
      put(dir, 'repeat.md', 'again ' * 120);
    }
    put(changed, 'bridge.md', first);
    final files = {
      for (final dir in [original, changed])
        for (final f in dir.listSync()) f.path: File(f.path).readAsStringSync(),
    };
    final left = original.path, right = changed.path;
    final location = json(['locate', left, 'bridge.md', 'right.md']);
    check(
      location['found'] == true &&
          location['leftLine'] == 2 &&
          location['rightLine'] == 1 &&
          location.length == 3,
      'Arabic phrase location',
    );
    final coverage = json(['coverage', left, '100']);
    check(
      coverage['pairs'].length == 2 &&
          coverage['tooShort'].single == 'short.txt',
      'Directional coverage',
    );
    final overlap = json(['overlap', left, '25']);
    check(
      overlap['pairs'].length == 2 &&
          overlap['pairs'].every((p) => p['percent'] == 25),
      'Symmetric overlap',
    );
    final groups = json(['groups', left, '25']);
    check(
      groups['groups'].single['indirectPaths'].single.join(',') ==
          'left.md,bridge.md,right.md',
      'Indirect connection',
    );
    check(groups['isolated'].length == 2, 'Isolated files');
    final changes = json(['overlap-diff', left, right, '25']);
    check(
      changes['persistent'].length == 1 &&
          changes['resolved'].length == 1 &&
          changes['new'].isEmpty,
      'Snapshot changes',
    );
    final report = run(['overlap-report', left, '25']);
    check(
      report.contains('Matching pairs: 2') &&
          !names.any(report.contains) &&
          !report.contains(first) &&
          !report.contains(second) &&
          !report.contains(root.path),
      'Markdown redaction',
    );
    check(
      files.entries.every((e) => File(e.key).readAsStringSync() == e.value),
      'Inputs unchanged',
    );

    final normalized = folder('normalized-variants');
    manifest(normalized, ['c.md', 'a.md', 'b.md']);
    const cycle = 'alpha beta gamma alpha beta';
    put(normalized, 'a.md', cycle);
    put(normalized, 'b.md', 'BETA, GAMMA\nALPHA BETA GAMMA ALPHA');
    put(normalized, 'c.md', cycle);
    final equivalents =
        json(['overlap', normalized.path, '100'])['pairs'] as List;
    check(
      equivalents.length == 3 &&
          equivalents.every(
            (pair) =>
                pair['shared'] == 3 &&
                pair['union'] == 3 &&
                pair['percent'] == 100 &&
                pair['identicalBytes'] ==
                    (pair['left'] == 'a.md' && pair['right'] == 'c.md'),
          ),
      'Equivalent triple sets retain original file identity',
    );
    final equivalentCoverage =
        json(['coverage', normalized.path, '100'])['pairs'] as List;
    check(
      equivalentCoverage.length == 3 &&
          equivalentCoverage.every(
            (pair) => pair['leftPercent'] == 100 && pair['rightPercent'] == 100,
          ),
      'Equivalent triple sets retain directional coverage',
    );
    final originalLines = json(['locate', normalized.path, 'a.md', 'b.md']);
    check(
      originalLines['leftLine'] == 1 && originalLines['rightLine'] == 2,
      'Equivalent triple sets preserve independent original line locations',
    );

    final repeated = folder('repeated-variants');
    manifest(repeated, ['d.md', 'a.md', 'c.md', 'b.md']);
    for (final name in ['a.md', 'c.md']) {
      put(repeated, name, 'one two three four five');
    }
    for (final name in ['b.md', 'd.md']) {
      put(repeated, name, 'one two three four six');
    }
    final atOverlap = json(['overlap', repeated.path, '50'])['pairs'] as List;
    final crossOverlap = atOverlap.where((pair) => !pair['identicalBytes']);
    check(
      atOverlap.length == 6 &&
          crossOverlap.length == 4 &&
          crossOverlap.every(
            (pair) => pair['shared'] == 2 && pair['union'] == 4,
          ),
      'Retain distinct file pairs with exact overlap at the boundary',
    );
    check(
      json(['overlap', repeated.path, '51'])['pairs'].length == 2,
      'Reject every cross-variant pair above the overlap boundary',
    );
    final atCoverage = json(['coverage', repeated.path, '66'])['pairs'] as List;
    check(
      atCoverage.where((pair) => pair['leftPercent'] == 66).length == 4 &&
          atCoverage.length == 6,
      'Retain cross-variant coverage at its lower threshold',
    );
    check(
      json(['coverage', repeated.path, '67'])['pairs'].length == 2,
      'Reject every cross-variant pair above the coverage boundary',
    );

    final marks = folder('marks');
    manifest(marks, ['a.md', 'b.md']);
    for (final name in ['a.md', 'b.md']) {
      put(marks, name, 'किताब');
    }
    final shortMarked = json(['overlap', marks.path, '100']);
    check(
      shortMarked['tooShort'].length == 2 && shortMarked['pairs'].isEmpty,
      'Single marked words are too short',
    );
    check(
      json(['groups', marks.path, '1'])['groups'].isEmpty,
      'No false group',
    );
    check(
      !json(['locate', marks.path, 'a.md', 'b.md'])['found'],
      'No false marked phrase',
    );
    put(marks, 'a.md', 'cafe\u0301 den See');
    put(marks, 'b.md', 'cafe den See');
    check(
      json(['coverage', marks.path, '100'])['pairs'].isEmpty,
      'Retain accent distinction',
    );
    put(marks, 'a.md', 'किताब\ncafe\u0301\nمَرْحَبًا');
    put(marks, 'b.md', 'क\ncafe\nم');
    List<dynamic> search(String query) =>
        jsonDecode(run(['search', marks.path, query])) as List<dynamic>;
    check(search('किताब').single['file'] == 'a.md', 'Exact marked word');
    check(search('क').single['file'] == 'b.md', 'No partial Hindi token');
    check(search('cafe').single['file'] == 'b.md', 'Unaccented search');
    check(search('cafe\u0301').single['file'] == 'a.md', 'Accented search');
    check(
      json([
            'preview',
            marks.path,
            'م',
          ])['request']['passages'].single['file'] ==
          'b.md',
      'No false Arabic evidence',
    );

    put(marks, 'a.md', '${'x' * 597} cafe\u0301');
    put(marks, 'b.md', '${'z' * 1200} end');
    final crossing = search('cafe\u0301').single;
    check(
      crossing['file'] == 'a.md' && crossing['offset'] == 598,
      'Recover crossing token',
    );
    check(search('ca').isEmpty, 'No invented first fragment');
    check(search('z' * 600).isEmpty, 'No oversized token fragment');

    put(marks, 'a.md', 'क्\u200dष्\u200dण');
    put(marks, 'b.md', 'क्\u200dष्\u200dण');
    check(
      json(['overlap', marks.path, '100'])['tooShort'].length == 2,
      'Joined word cannot become a triple',
    );
    put(marks, 'a.md', 'می\u200cروم');
    put(marks, 'b.md', 'می');
    check(search('می\u200cروم').single['file'] == 'a.md', 'Joined search');
    check(search('می').single['file'] == 'b.md', 'No joined partial search');

    final bounds = folder('bounds');
    manifest(bounds, ['a.md', 'b.md']);
    put(bounds, 'a.md', 'x ' * 125000);
    put(bounds, 'b.md', 'x ' * 125000);
    final exact = json(['overlap', bounds.path, '100']);
    check(
      exact['pairs'].single['shared'] == 1 &&
          exact['pairs'].single['identicalBytes'] == true,
      'Exact word budget and repeated terms',
    );
    put(bounds, 'b.md', 'x ' * 125001);
    for (final command in ['overlap', 'coverage', 'groups', 'overlap-report']) {
      run([command, bounds.path, '1'], invalid: true);
    }
    run(['locate', bounds.path, 'a.md', 'b.md'], invalid: true);
    run(['overlap-diff', left, bounds.path, '1'], invalid: true);

    // Identical text may share a triple index, but not a word budget.
    manifest(bounds, ['a.md', 'b.md', 'c.md']);
    for (final name in ['a.md', 'b.md', 'c.md']) {
      put(bounds, name, 'x ' * 83334);
    }
    run(['overlap', bounds.path, '100'], invalid: true);
    run(['coverage', bounds.path, '100'], invalid: true);

    // Per-file and aggregate byte limits, without triggering the word budget.
    final full = List.generate(16, (i) => 'file$i.md');
    manifest(bounds, full);
    for (final name in full) {
      put(bounds, name, '.' * 262144);
    }
    check(
      json(['overlap', bounds.path, '1'])['tooShort'].length == 16,
      'Exact 4 MiB',
    );
    put(bounds, full.first, '.' * 262145);
    run(['overlap', bounds.path, '1'], invalid: true);
    put(bounds, full.first, '.' * 262144);
    put(bounds, 'extra.md', '.');
    manifest(bounds, [...full, 'extra.md']);
    run(['overlap', bounds.path, '1'], invalid: true);

    final many = List.generate(64, (i) => 'note$i.md');
    manifest(bounds, many);
    for (final name in many) {
      put(bounds, name, first);
    }
    check(
      json(['overlap', bounds.path, '100'])['pairs'].length == 2016,
      '64-file overlap',
    );
    check(
      json(['groups', bounds.path, '100'])['groups'].single['members'].length ==
          64,
      '64-file group',
    );
    check(
      run(['overlap-report', bounds.path, '100'])
          .contains('Matching pairs: 2016'),
      '64-file report',
    );
    // Distinct texts form a nearly complete graph: the two endpoints share
    // one triple (33%), while each middle document covers both at 50%.
    for (final (i, name) in many.indexed) {
      put(bounds, name, switch (i) {
        0 => 'one two three four',
        63 => 'two three four five',
        _ => 'one two three four five unique$i',
      });
    }
    final nearClique = json(['groups', bounds.path, '50'])['groups'].single;
    check(
      nearClique['direct'].length == 2015 &&
          jsonEncode(nearClique['indirectPaths']) ==
              '[["note0.md","note1.md","note63.md"]]',
      'Distinct near-clique with one indirect pair',
    );
    final clique = json(['groups', bounds.path, '33'])['groups'].single;
    check(
      clique['direct'].length == 2016 && clique['indirectPaths'].isEmpty,
      'Distinct clique with no indirect pairs',
    );
    manifest(bounds, [...many, 'extra.md']);
    run(['overlap', bounds.path, '1'], invalid: true);

    manifest(bounds, ['repeat.md']);
    put(bounds, 'repeat.md', 'a a a a a');
    for (final bad in ['0', '101', '0x10', 'invalid']) {
      run(['overlap', bounds.path, bad], invalid: true);
    }
    manifest(bounds, ['repeat.md', 'repeat.md']);
    run(['overlap', bounds.path, '1'], invalid: true);
    manifest(bounds, ['../original/left.md']);
    run(['overlap', bounds.path, '1'], invalid: true);
    manifest(bounds, ['bad.md']);
    File('${bounds.path}/bad.md').writeAsBytesSync([0xff]);
    run(['overlap', bounds.path, '1'], invalid: true);
    File('${bounds.path}/bad.md').writeAsBytesSync([0]);
    run(['overlap', bounds.path, '1'], invalid: true);
    if (!Platform.isWindows) {
      File('${bounds.path}/bad.md').deleteSync();
      Link('${bounds.path}/bad.md').createSync('${original.path}/left.md');
      run(['overlap', bounds.path, '1'], invalid: true);
    }
    if (!Platform.isWindows) {
      final linked = Link('${root.path}/linked')..createSync(original.path);
      for (final suffix in ['', '/', '/.', '//./']) {
        run(['overlap-report', '${linked.path}$suffix', '1'], invalid: true);
      }
      check(
        json(['overlap', '${original.path}/.//', '25'])['pairs'].length == 2,
        'Accept a real directory with separators',
      );
      final originalManifest = File('${original.path}/sources.json');
      final saved = originalManifest.renameSync('${original.path}/saved.json');
      Link(originalManifest.path).createSync(saved.path);
      run(['overlap-report', original.path, '1'], invalid: true);
      Link(originalManifest.path).deleteSync();
      saved.renameSync(originalManifest.path);
    }
    final unreadable = folder('read-errors');
    manifest(unreadable, ['private-sentinel.md']);
    put(unreadable, 'private-sentinel.md', 'one two three');
    if (Platform.isLinux || Platform.isMacOS) {
      // Root and some filesystems can still read mode-000 files. Only assert
      // the CLI rejection when the same account actually cannot open them.
      for (final name in ['private-sentinel.md', 'sources.json']) {
        final file = File('${unreadable.path}/$name');
        final chmod = Process.runSync('chmod', ['000', file.path]);
        if (chmod.exitCode != 0) continue;
        try {
          var denied = false;
          try {
            file.openSync().closeSync();
          } on FileSystemException {
            denied = true;
          }
          if (denied) {
            final error = run([
              'overlap-report',
              unreadable.path,
              '1',
            ], invalid: true);
            check(
              error.contains(
                    name == 'sources.json'
                        ? 'Source manifest'
                        : 'Source index 1',
                  ) &&
                  error.contains('Check permissions'),
              'Actionable redacted error',
            );
          } else {
            print('Skipped mode-000 check: file remains readable.');
          }
        } finally {
          check(
            Process.runSync('chmod', ['600', file.path]).exitCode == 0,
            'Restore fixture permissions',
          );
        }
      }
    }
    put(
      unreadable,
      'sources.json',
      '{"schema":1,"files":["private-sentinel.md"',
    );
    check(
      run([
        'overlap-report',
        unreadable.path,
        '1',
      ], invalid: true).contains('Source manifest'),
      'Malformed manifest diagnosis',
    );
    manifest(unreadable, ['private-sentinel.md']);
    File('${unreadable.path}/private-sentinel.md')
        .writeAsBytesSync([0xff, ...utf8.encode('private-sentinel')]);
    check(
      run([
        'overlap-report',
        unreadable.path,
        '1',
      ], invalid: true).contains('Invalid UTF-8 at source index 1'),
      'Invalid source encoding diagnosis',
    );
    print('Collection workflow passed ($calls CLI invocations).');
  } finally {
    root.deleteSync(recursive: true);
  }
}
