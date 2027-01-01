# Evaluation dashboard · Auswertungen

[English](#run-locally) · [Deutsch](#lokaler-start) · [Agent](../README.md) · [Library](../packages/dart_evals/README.md)

## Run locally

From this directory, with Flutter, Dart, curl and a browser supporting Web Locks and IndexedDB, run the following commands.

```sh
flutter pub get
dart tool/setup_sqlite.dart
flutter run -d web-server --web-hostname localhost --web-port 7357
```

Open [the dashboard](http://localhost:7357) in a regular browser profile. Use the same origin each time. The Chrome debug launcher can use a temporary profile. For a release build, use the following command from this directory. Serve the entire build/web folder over HTTPS or localhost, including licenses/ and assets/NOTICES.

```sh
sh ../tool/packaging/package_dashboard.sh
```

Serve sqlite3.wasm as application/wasm. The development download and release module have separate SHA-256 pins. For the Debian x64 release builder and its prerequisites, see the [source build and notices](../docs/legal/flutter-licenses.md#sqlite-wasm-release-build).

### Import and recovery

1. Paste one run report or an array of reports into Report JSON. Comparison summaries and judge labels are different formats.
2. Select Import. The entire batch must validate before insertion. Exact duplicate summaries are ignored.
3. Select a timestamp. The preceding row is the baseline. Different IDs or repeat counts disable comparison.
4. Toggle Failures only to see IDs that failed at least once.
5. Reload to restore history. Reload also picks up changes made in another tab.

The browser stores /history.sqlite in IndexedDB under dai-evals-v1. Operations use an exclusive Web Lock, reopen the database and await pending writes. The reports_v1 table stores a unique normalized JSON summary for each run. Prompt text, generated content, raw error messages and trace spans are omitted. IDs and model names remain visible. Clearing history affects this site's stored reports across tabs. There is no cloud backup. Keep the original JSON and reimport it after a browser reset.

## Lokaler Start

Nutze die Befehle oben im Verzeichnis eval_dashboard. Das Setup prüft die WebAssembly-Datei vor der Verwendung. Die erste Einrichtung braucht Internetzugriff, sofern die geprüfte Datei noch fehlt. Der Webserver muss sowohl die Flutter-Anwendung als auch sqlite3.wasm ausliefern.

### Häufige Fragen

**Weshalb ist die Historie in Firefox leer, obwohl sie in Chrome vorhanden ist?**

Die Daten gehören zum jeweiligen Browserprofil und zur Kombination aus Protokoll, Host und Port. Verwende dieselbe Adresse oder importiere die ursprünglichen Berichte erneut.

**Warum ändert sich nach dem Import die Anzahl der Läufe nicht?**

Die Datenbank erkennt eine identische Zusammenfassung. Ein erneuter Import derselben Datei verändert die Statistik nicht.

**Wie kann ich Einträge wiederherstellen?**

Importiere die ursprünglichen JSON-Berichte. Eine Bestätigung von Clear history entfernt alle gespeicherten Zusammenfassungen für diese Website. Die Originaldateien bleiben erhalten.

**Welche Daten verarbeitet die Oberfläche?**

Die Oberfläche liest den eingefügten JSON-Text lokal und speichert eine reduzierte Zusammenfassung. Gib keine vertraulichen Inhalte in die Zwischenablage. Für die Visualisierung genügt ein Standardbericht ohne Aufzeichnung.

### Tests

```sh
dart analyze
flutter test
```

The widget test covers import and regression display. The SQLite test uses a temporary database to check atomic rollback, duplicate detection, redaction, reopening and deletion. Browser storage requires an additional reload check in a dedicated browser profile.
