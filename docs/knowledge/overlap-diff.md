# Compare overlap findings across snapshots

Run `dai kb overlap-diff OLD NEW MIN_PERCENT` with two directories that each contain a sources.json manifest. The command reads the listed files locally and prints JSON. It applies the same inclusive threshold (1–100) and [overlap grouping](groups.md) similarity measure to both snapshots. Each collection has its own 64-file and 250,000-word limits.

## Try it

To check a baseline, compare the bundled example to itself.

```sh
dart agent.dart kb overlap-diff examples/overlap examples/overlap 71
```

The pair original.md and revised.md persists with five shared triples out of seven on both sides. Raising the threshold to 72 leaves all three lists empty.

For an example with changes, create directories named old and current. In each, save `{"schema":1,"files":["a.md","b.md","z.md"]}` as sources.json and populate the files as follows.

| File | old | current |
| --- | --- | --- |
| a.md | one two three | one two three four |
| b.md | one two three four | one two three |
| z.md | two three four | two three four |

```sh
dart agent.dart kb overlap-diff old current 50
```

| List | Pair | Meaning |
| --- | --- | --- |
| `new` | a.md and z.md | Only the current pair reaches 50%. |
| `persistent` | a.md and b.md | Both snapshots qualify, even if the score changes. |
| `resolved` | b.md and z.md | Only the old pair reaches 50%. |

Each list is sorted by the two filenames. The `before` and `after` observations contain the shared triple count, union size, whole percentage rounded down and byte equality flag. A null observation means the pair did not qualify or could not be compared in that snapshot.

Check `addedFiles`, `removedFiles`, `tooShortBefore` and `tooShortAfter` before interpreting a change. Matching uses exact case-sensitive names, so renaming a file can resolve one pair and create another. Reports omit document text but expose filenames. Review them before sharing.

Run `dart test/knowledge/test_overlap_changes.dart` for the standalone comparison checks and `dart test/knowledge/test_overlap.dart` for command integration with dependencies installed.
