# Export an indexed Markdown overlap report

Use this offline command with a directory containing a sources.json manifest.

```sh
dart agent.dart kb overlap-report examples/overlap 71
```

Save the output in a separate location if you want to share it.

```sh
dai kb overlap-report examples/overlap 71 > overlap-report.md
```

The example summary lists four files, one matching pair and short file index 3. It includes a row like this.

| File index A | File index B | Shared triples | Union | Overlap | Identical bytes |
| ---: | ---: | ---: | ---: | ---: | :---: |
| 1 | 2 | 5 | 7 | 71% | no |

Indexes start at 1 and follow the current manifest's files array. In the example, indexes 1 and 2 map locally to revised.md and original.md. Keep the manifest private and retain its order if you need to resolve the indexes later.

The threshold accepts integers from 1 to 100 and applies the same inclusive similarity measure as `kb overlap`. At 72 the example contains no matching pairs. Short files are listed by index. The Markdown contains fixed labels, numeric counts, indexes and a yes/no byte equality indicator. It contains no filenames, directory paths, source text or digests.

If a collection cannot be opened, the command exits unsuccessfully and produces no Markdown. Reader diagnostics use fixed messages and one-based source indexes instead of raw OS exceptions and absolute paths. For a failed source index, inspect the corresponding manifest entry locally. Save standard output separately from standard error, and review both before sharing.

The result is suitable for review before sharing. File counts, matching patterns and exact duplicate indicators may still be sensitive. This report does not guarantee anonymization. It reads the collection without modifying it. The existing limits of 64 files and 250,000 words apply.

Run `dart test/knowledge/test_overlap_markdown.dart` for standalone renderer checks and `dart test/knowledge/test_overlap.dart` for command integration with dependencies installed.
