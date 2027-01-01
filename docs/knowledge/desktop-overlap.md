# Configure document overlap in Knowledge

1. Open the desktop Knowledge page.
2. Enter the directory containing sources.json.
3. Next to **Find similar documents**, set **Overlap threshold (%)** to a whole number from 1 through 100. The default is 70.
4. Choose **Find similar documents**.

The report shows the chosen minimum and the number of matching pairs. It uses the same symmetric shared-triple-to-union ratio as the CLI. The example collection reports one pair at 71 percent and none at 72. At most 50 pairs are shown, with the total count and a note if more exist.

Editing the threshold, directory or other input clears the previous result. Invalid values disable the overlap action. While a report runs, the inputs are disabled and the progress indicator is shown. A result from an earlier input generation is discarded. If files change outside the app, run the report again.

For all pairs or an indexed Markdown report, use [the CLI](overlap-report.md).

```sh
cd desktop
flutter pub get
flutter test test/overlap_test.dart
```

The standalone parsing and summary test can be run at the repository root with `dart test/knowledge/test_overlap_summary.dart`.
