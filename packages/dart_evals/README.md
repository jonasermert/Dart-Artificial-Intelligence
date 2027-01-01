# dart_evals

Independent Dart package with no runtime dependencies. Use a local path dependency on this directory or a Git dependency with path packages/dart_evals. Run from this directory with Dart 3.13 or newer.

```sh
dart pub get
dart analyze
dart run test/check.dart
```

```dart
import 'package:dart_evals/dart_evals.dart';

Future<Data> evaluate(Model generate) => Runner().run(
  [Task('export', 'How many files are missing from 14 if 11 arrived?', '3')],
  generate, version: 'model-a/prompt-1', repeat: 3,
);
```

Use a fresh session per call. A timeout stops waiting but cannot cancel the underlying client. The example suite contains 30 authored tasks including commands derived from the agent documentation, not private production conversations. The test oracle validates the harness only.

Exact checks trim outer whitespace. Contains checks ignore case. JSON checks require the reference scalar fields and allow extra keys. Register domain checks through Runner(custom: ...). Never execute generated code in the host process.

Each report includes attempt-level generation and grading spans in microseconds. A successful span can still produce a failed check. anyPass and allPass are observed fractions of cases passing at least once or every time. Compare only unchanged datasets with stable IDs and equal repeat counts. Version IDs should include model and prompt revisions.

Recording is opt-in. With record enabled, protect the report like the source data. Runner.replay regrades stored outputs with the current checks without issuing requests. Old spans describe the original run. judge returns separate labels. Have a reviewer independently assign human booleans (true for acceptable) before inspecting judge verdicts. Use calibrate on held-out labels and inspect false negatives. Do not tune against the held-out set.

## English

[Deutsch](#deutsch) · [Agent CLI](../../docs/evaluation/evals.md) · [Dashboard](../../eval_dashboard/README.md) · [Verification](../../docs/evaluation/eval-verification.md)

### Design

Each task has a stable ID, a prompt, an expected result and a rule. The runner calls the supplied asynchronous model function for every trial. It records separate generation and grading spans. A returned answer can fail its rule even when both spans succeed.

| Rule | Accepts | Rejects |
|---|---|---|
| exact | Outer whitespace around the reference | Additional text, different case |
| contains | A case-insensitive substring | A synonym without the requested substring |
| json | Object containing the required scalar fields | Malformed JSON, missing fields, wrong scalar types |

### Use in another project

Point your pubspec at this folder. Adjust the relative path to match your checkout.

```yaml
dependencies:
  dart_evals:
    path: ../dart-agent/packages/dart_evals
```

The following complete example accepts a numeric tolerance and compares two model adapters. Save it as bin/example.dart in the consuming project and run dart run bin/example.dart.

```dart
import 'package:dart_evals/dart_evals.dart';

Future<void> main() async {
  final runner = Runner(custom: {
    'near': (actual, expected) {
      final number = double.tryParse(actual);
      return number != null &&
          (number - double.parse(expected)).abs() <= 0.001;
    },
  });
  final suite = [
    Task('rounding-1', 'Return the measurement', '96.124991', rule: 'near'),
  ];
  final a = await runner.run(suite, (_) async => '96.125',
      version: 'fixture-a', record: true);
  final b = await runner.run(suite, (_) async => '96.2',
      version: 'fixture-b');
  print(compare(a, b));
  print(runner.replay(a)['passed']);
}
```

The comparison lists rounding-1 as a regression. The replay passes one trial. Replace the fixture lambdas with an adapter returning a Future of String. Give model adapters their own cancellation policy and keep side effects outside evaluation.

### Reading a report

| Field | Interpretation |
|---|---|
| total, passed, errors | Attempt counts. Errors are included among failures. |
| anyPass | Fraction of task IDs with at least one successful attempt |
| allPass | Fraction of task IDs that passed every attempt |
| rows | Per-attempt outcome, span durations in microseconds and optional error type |
| task, output | Sensitive details available only for recorded trials when generated |

If two IDs pass respectively three and one times out of three, the trial success rate is 4/6, anyPass is 1 and allPass is 0.5. These are sample observations. Compare matching tasks under equivalent conditions. Changing the content behind an ID is not detected.

### Judge calibration

The judge receives question, reference and answer. Reject malformed verdicts and inspect the evidence manually. Provide a separate independent human decision for each ID and attempt. A true label means acceptable. In calibration the positive class is a defect. Recall asks how many real defects were caught. Precision asks how many flagged answers were defective. Undefined ratios are null. A two-item example is useful for checking the pipeline but cannot estimate production accuracy.

## Deutsch

### Einstieg und Testdaten

Die Bibliothek läuft unabhängig von Flutter, Ollama und der CLI. Binde den Paketpfad wie oben gezeigt ein und übergib dem Runner eine asynchrone Funktion, die einen Prompt annimmt und Text zurückgibt. Mit fest vorgegebenen Antworten kannst du den Bewertungsablauf lokal prüfen.

Der [Beispieldatensatz](example/cases.json) umfasst 30 selbst erstellte Aufgaben. Die Bereiche sind Dart, Flutter, CLI und Regressionen. Ergänze anonymisierte eigene Fälle und halte einen Teil für die abschließende Prüfung zurück.

```json
[
  {
    "id": "export-1",
    "prompt": "14 Dateien gelesen, 11 gesendet. Antworte als JSON mit missing.",
    "expected": "{\"missing\":3}",
    "rule": "json"
  }
]
```

Bei der JSON-Regel steht die Referenz als Zeichenkette im Datensatz. Zusätzliche Felder sind zulässig. Verwende für verschachtelte Strukturen eine eigene Prüffunktion.

### Bewertungsablauf

1. Starte mit einer einzelnen Aufgabe und kontrolliere das erwartete Format.
2. Wiederhole die Suite mit identischer Konfiguration. Prüfe getrennt, wie viele Aufgaben mindestens einmal und wie viele jedes Mal bestanden wurden.
3. Ändere nur eine Variable, etwa das Modell. Vergleiche die beiden Berichte.
4. Nimm eine auffällige Antwort nur bei Bedarf mit record auf. Ein Replay bewertet dieselbe Antwort erneut und startet keinen Modellaufruf.
5. Lass schwer prüfbare Fälle unabhängig beurteilen. Vergleiche das Urteil des Modells mit den menschlichen Bewertungen und prüfe besonders übersehene Fehler.

### Häufige Fehler

| Problem | Lösung |
|---|---|
| Ungültige Suite | Prüfe eindeutige IDs, ausgefüllte Felder, bekannte Regeln und 1 bis 100 Wiederholungen. |
| Replay scheitert | Nutze einen aufgezeichneten Lauf und registriere dieselben benutzerdefinierten Regeln. |
| Gute Erklärung fällt durch | Eine exakte Prüfung akzeptiert keine zusätzliche Prosa. Prüfe getrennt, ob die Aufgabe eine reine Ausgabe verlangt. |
| Judge liefert kein JSON | Prüfe Modell und Ausgabeschema. Werte eine fehlerhafte Bewertung niemals als Freigabe. |
| Recall ist null | Im bewerteten Ausschnitt fehlen tatsächlich fehlerhafte Fälle. Erweitere den Datensatz. |

Weitere Beispiele findest du in der [CLI-Anleitung](../../docs/evaluation/evals.md) und im [Dashboard-Handbuch](../../eval_dashboard/README.md).

### Widersprüche erkennen

Ein Judge-Urteil enthält neben judge und human zwei zusätzliche Felder. **rulePass** übernimmt das Ergebnis der ursprünglichen Prüfregel. Bei einem Fehler in der Bewertung ist es null. **needsReview** ist wahr, wenn Regel und Modell voneinander abweichen oder die Regel nicht ausgewertet werden konnte. Ein übereinstimmendes Urteil garantiert keine fachliche Korrektheit.

Beispiel: Eine Antwort kann den richtigen Befehl nennen und durch zusätzliche Prosa eine strenge Formatvorgabe verletzen. Prüfe bei solchen Fällen, ob du das Format oder die fachliche Richtigkeit beurteilst. Bewerte die Fälle unabhängig, bevor du die Modellurteile ansiehst. Leere Begründungen und die wörtliche Übernahme des früheren Beispieltexts führen zu einer FormatException.

### Reviewing disagreements

The judge output preserves the recorded check in **rulePass** and marks disagreement or a missing check due to an error with **needsReview**. The flag helps prioritize review. Sample agreements as well to catch shared mistakes. The original rule and model decision stay separate. Human labels remain unset until review. Empty reasons and copies of the previous prompt placeholder are invalid verdicts. If a verdict is malformed, the judge call fails and does not produce a partial report.
