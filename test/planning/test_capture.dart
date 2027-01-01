import 'dart:io';

import '../../desktop/lib/planning/capture.dart';
import '../../desktop/lib/planning/journal.dart';
import '../prompts/test_prompt.dart' show check, reject;

void main() {
  final template = draftTemplate('2027-01-08', 'Trial');
  check(Entry.parse('note.md', template).notes.length == 5);
  reject(() => draftTemplate('2027-01-08', 'Bad\n# Heading'));
  reject(() => draftTemplate('2027-02-29', 'Bad'));
  final source = template
      .replaceAll('<replace>', 'Review')
      .replaceFirst('[ ] Review', '[ ] Review minutes:15');
  final draft = Draft.parse(source);
  check(draft.summary['minutes'] == 15 && draft.summary['open'] == 1);
  for (final invalid in [
    template,
    source.replaceFirst('minutes:15', 'minutes:0'),
    source.replaceFirst('minutes:15', '!low !high'),
    source.replaceFirst('## Checks\n- Review', ''),
  ]) {
    reject(() => Draft.parse(invalid));
  }
  final sensitive = source
      .replaceFirst('Trial', 'person@example.invalid')
      .replaceFirst('Review', 'token=EXAMPLE')
      .replaceFirst('[ ] Review', '[ ] https://example.invalid');
  final findings = privacyFindings(sensitive);
  check(
    findings.length == 3 &&
        findings.first['line'] == 1 &&
        !findings.toString().contains('EXAMPLE'),
  );
  check(privacyFindings(source).isEmpty);
  final masked = Draft.parse(sensitive).masked();
  check(
    privacyFindings(masked).isEmpty &&
        masked.contains('[ ] [withheld]') &&
        masked.contains('## Checks'),
  );
  check(
    Draft.parse(sensitive.replaceFirst('[ ]', '[x]'))
        .masked()
        .contains('[x] [withheld]'),
  );
  final plan = CapturePlan.single(draft);
  check(
    plan.digest.length == 64 && plan.digest == CapturePlan.single(draft).digest,
  );
  check(
    plan.digest !=
        CapturePlan.single(Draft.parse(source.replaceFirst('Trial', 'Edit')))
            .digest,
  );
  check(CapturePlan.single(Draft.parse(sensitive)).flagged == 3);
  final tmp = Directory.systemTemp.createTempSync();
  try {
    reject(() => plan.save(tmp.path, 'stale'));
    final blocked = CapturePlan.single(Draft.parse(sensitive));
    reject(() => blocked.save(tmp.path, blocked.digest));
    check(tmp.listSync().isEmpty);
    final dir = plan.save(tmp.path, plan.digest)['directory'] as String;
    check(Journal.open(dir).entries.single.title == 'Trial');
  } finally {
    tmp.deleteSync(recursive: true);
  }
  final baseTmp = Directory.systemTemp.createTempSync();
  try {
    final base = plan.save(baseTmp.path, plan.digest)['directory'] as String;
    final combined = extendJournal(draft, base);
    check(combined.name.endsWith('02-session.md'));
    final output = combined.save(baseTmp.path, combined.digest)['directory'];
    check(
      Journal.open(output).entries.length == 2 &&
          Journal.open(base).entries.length == 1,
    );
    File('$base/${plan.name}')
        .writeAsStringSync(source.replaceFirst('Trial', 'Edit'));
    reject(
      () => extendJournal(draft, base).save(baseTmp.path, combined.digest),
    );
  } finally {
    baseTmp.deleteSync(recursive: true);
  }
  final verifyTmp = Directory.systemTemp.createTempSync();
  try {
    final dir = plan.save(verifyTmp.path, plan.digest)['directory'] as String;
    check(verifyCapture(dir, plan.digest)['valid'] == true);
    reject(() => verifyCapture(dir, 'other'));
    final extra = File('$dir/extra.txt')..writeAsStringSync('extra');
    reject(() => verifyCapture(dir, plan.digest));
    extra.deleteSync();
    File('$dir/${plan.name}').writeAsStringSync('changed');
    reject(() => verifyCapture(dir, plan.digest));
  } finally {
    verifyTmp.deleteSync(recursive: true);
  }
  check(reviewPrivacy('examples/journal').startsWith('Potential findings ('));
}
