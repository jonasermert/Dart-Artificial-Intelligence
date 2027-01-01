# Review groups of related documents

Run the read-only command against a directory with a sources.json manifest.

```sh
dart agent.dart kb groups examples/overlap 71
```

The example groups original.md and revised.md together because five of their seven distinct three-word phrases are shared. The file other.rst appears under `isolated` and index.txt under `tooShort` because it has fewer than three words.

## Trace a connection

Try the following three files in a new directory. List them in sources.json as `{"schema":1,"files":["a.md","b.md","z.md"]}`.

| File | Contents |
| --- | --- |
| a.md | one two three |
| b.md | one two three four |
| z.md | two three four |

Run `dai kb groups DIRECTORY 50` with that directory. The report lists each connected component with at least two files under `groups`.

- `members` lists the three filenames in sorted order.
- `direct` contains the two scored pairs from `kb overlap`. Each outer document shares one of two distinct triples with b.md.
- `indirectPaths` contains `[["a.md","b.md","z.md"]]`. The endpoints share no triples. The middle file explains why they belong to the same group.

At 51 percent all three files become isolated. The threshold is inclusive and accepts integers from 1 to 100. It measures shared triples divided by the union. For short passages embedded in larger files, see [directional coverage](coverage.md).

Each indirect pair gets one shortest path, with filename order breaking ties. Direct pairs do not need a path search. In dense components, the search skips members with no later indirect destinations and stops once the required shortest paths have been discovered. A path does not imply matching meaning or justify deleting a document. The report omits source text but includes filenames. Review these before sharing. The existing limits of 64 files and 250,000 words apply.

Run `dart test/knowledge/test_overlap_groups.dart` for standalone graph checks (including complete and nearly complete 64-file graphs) and `dart test/knowledge/test_overlap.dart` for command integration with dependencies installed.
