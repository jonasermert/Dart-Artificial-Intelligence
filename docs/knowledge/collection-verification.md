# Collection workflow verification

This development check uses the post-v132 source and leaves the v132 preview unchanged.

## Run the complete workflow

From the repository root with dependencies installed:

```sh
dart pub get
dart analyze agent.dart desktop/lib/knowledge/knowledge.dart desktop/lib/knowledge/word_triples.dart test/knowledge/test_collection_workflow.dart
dart compile exe agent.dart -o dai-check
dart test/knowledge/test_collection_workflow.dart ./dai-check
dart test/knowledge/test_knowledge.dart
dart test/knowledge/test_overlap.dart
dart test/knowledge/test_word_triples.dart
dart test/knowledge/test_word_marks.dart
dart test/knowledge/test_search_boundaries.dart
dart test/knowledge/test_overlap_groups.dart
dart test/knowledge/test_overlap_changes.dart
dart test/knowledge/test_overlap_markdown.dart
dart test/knowledge/test_overlap_summary.dart
```

The workflow test invokes the executable 60 times on Linux on temporary fixtures. It covers multilingual content, combining marks, exact lexical search, evidence previews, repeated terms, all six collection overlap commands, redaction, invalid input and read-only behavior.

## Verified boundaries

| Limit | Accepted | Rejected |
| --- | ---: | ---: |
| Words per collection | 250,000 | 250,001 |
| Bytes per file | 262,144 | 262,145 |
| Bytes per collection | 4,194,304 | 4,194,305 |
| Files per collection | 64 | 65 |
| Percentage | 1–100 | 0 and 101 |

Duplicate names, parent paths, malformed UTF-8, embedded NUL bytes and symbolic links were rejected by the compiled CLI. A 64-file collection can yield 2,016 distinct pairs.

## Measured limits (initial scanner)

Measured on Linux x86-64 with Dart 3.14.4 and a native executable. The fixture has 64 files and exactly 250,000 words, with nearly identical numbered terms. Each command was run three times at 99 percent (location used two files). Elapsed times include process startup. Memory is the maximum sampled Linux process high-water mark, so very brief peaks may be missed.

| Command | Median ms | Sampled peak KiB | Output bytes |
| --- | ---: | ---: | ---: |
| overlap | 787 | 54,568 | 209,084 |
| coverage | 749 | 54,936 | 262,748 |
| groups | 788 | 55,016 | 209,901 |
| overlap-report | 709 | 54,496 | 76,924 |
| overlap-diff | 1,341 | 71,608 | 378,504 |
| locate | 35 | 14,816 | 42 |

Repeat the measurements with `dart tool/retrieval/measure_collection.dart ./dai-check`. Results depend on input distribution, hardware and runtime. They are observations rather than performance guarantees.

The CLI checks used the actual locked native package sources obtained from version tags when package retrieval failed. The desktop dependencies were subsequently restored from upstream version tags and release commits. The full desktop widget suite passed all 17 tests on Flutter 3.50.4. Normal package retrieval was still unavailable, so verification used a local package mapping with verified Git blob hashes and the installed SDK test runner. The scanner compares lexical triples, not semantic equivalence. See [word boundaries](word-boundaries.md) for combining marks and the remaining Unicode limitations.

## Follow-up measurement: combining marks

The same fixture and procedure were repeated after changing the word scanner. All 33 compiled CLI invocations and the standalone collection regression tests passed.

| Command | Median ms | Sampled peak KiB | Output bytes |
| --- | ---: | ---: | ---: |
| overlap | 670 | 55,280 | 209,084 |
| coverage | 630 | 55,400 | 262,748 |
| groups | 659 | 55,380 | 209,901 |
| overlap-report | 614 | 55,332 | 76,924 |
| overlap-diff | 1,241 | 71,828 | 378,504 |
| locate | 35 | 14,652 | 42 |

Output sizes remained identical on this numbered-term fixture. These measurements do not establish a general speed improvement.

The subsequent search alignment added five executable-driven checks (38 total) for marked terms, accent distinctions and evidence selection. The benchmark above predates this alignment.

Boundary-aware passages added three more executable-driven cases (41 total), plus a standalone sweep of 84 window-boundary combinations. All 17 desktop widget tests passed again.

The subsequent directory-suffix regression added six Linux CLI cases (47 total), including direct and suffixed directory symlinks, a symlinked manifest, and an accepted real directory with a trailing dot or separator. Symlink-specific cases are skipped on Windows. The full desktop widget suite passed again. The collection reader assumes trusted ancestor directories and files that are not being replaced concurrently; the checks do not provide race-free filesystem confinement.

Error-path validation added four Linux CLI cases (51 total), for inaccessible source and manifest files, malformed JSON and invalid UTF-8. Both permission checks ran as a non-root account. All failed calls returned no standard output; diagnostics omitted the temporary collection path and private fixture marker. The permission cases can be skipped when the executing account can still read mode-000 files.

Join-control regression added three executable-driven cases (54 total) covering Indic joined tokens and Persian whole-token search. Detached controls cannot start words; joined and unjoined spellings remain distinct.

## Follow-up measurement: whole-token search and join controls

Repeated the same initial fixture after search boundary alignment and join-control support. Output sizes remained unchanged. This run observed higher elapsed times than the first follow-up; the change in case conversion and input-dependent costs merit further evaluation. These single-environment measurements do not establish a general regression or guarantee.

| Command | Median ms | Sampled peak KiB | Output bytes |
| --- | ---: | ---: | ---: |
| overlap | 877 | 55,376 | 209,084 |
| coverage | 852 | 55,336 | 262,748 |
| groups | 889 | 55,124 | 209,901 |
| overlap-report | 741 | 55,420 | 76,924 |
| overlap-diff | 1,715 | 72,452 | 378,504 |
| locate | 50 | 14,872 | 42 |

## Paired measurements: identical-text index reuse

The collection comparison commands now reuse the triple index for exactly equal decoded document text. Each manifest entry still counts toward the 250,000-word limit, and byte equality still uses the original file hashes. Shared triple sets are read-only. Location search still scans both selected documents independently.

A proposed ASCII-only case-conversion shortcut was not retained because repeated measurements did not show a reliable benefit. The following comparison uses the preceding join-control build and the final index-reuse build. Both executables ran three times per command with alternating order, no parallel widget tests, and exact standard-output comparisons. Both fixtures contain 64 files and 250,000 words. The near-duplicate fixture has two distinct text lengths; the disjoint fixture uses distinct numbered terms in every file.

```sh
dart tool/retrieval/compare_collection_builds.dart ./dai-baseline ./dai-candidate
```

| Command | Near-duplicate median ms (before / after) | Disjoint median ms (before / after) |
| --- | ---: | ---: |
| overlap | 677 / 206 | 679 / 705 |
| coverage | 608 / 189 | 700 / 753 |
| groups | 629 / 222 | 645 / 663 |
| overlap-report | 664 / 207 | 601 / 691 |
| overlap-diff | 1,266 / 401 | 1,209 / 1,240 |
| locate | 42 / 39 | 43 / 43 |

Every compared output was byte-identical. For near duplicates, sampled overlap peak memory fell from 55,352 to 16,680 KiB; overlap-diff fell from 72,336 to 25,056 KiB. Disjoint collections showed a small-to-moderate timing cost in this run and similar sampled memory. Retaining this optimization favors repeated documents, not every input distribution. Two additional compiled CLI cases (56 total) rejected identical copies exceeding the complete word budget.

## Paired measurements for threshold filtering

Coverage and overlap now compute the minimum number of shared triples from the requested percentage. A pair stops consuming set lookups when it has too many misses to reach that minimum. Accepted pairs keep their exact intersection size, percentage and ordering. The scanner still reads the complete collection and applies the same word and file limits.

Compare the previous and current Linux builds with the existing paired benchmark. The optional third argument defaults to 99. The measurements below used two 64-file, 250,000-word fixtures and compared all six command outputs.

```sh
dart tool/retrieval/compare_collection_builds.dart ./dai-baseline ./dai-candidate 99
dart tool/retrieval/compare_collection_builds.dart ./dai-baseline ./dai-candidate 1
```

| Fixture and threshold | Overlap median ms (before / after) | Coverage median ms (before / after) | Snapshot comparison median ms (before / after) |
| --- | ---: | ---: | ---: |
| Disjoint, 99% | 714 / 279 | 691 / 269 | 1,468 / 565 |
| Disjoint, 1% | 739 / 695 | 780 / 696 | 1,563 / 1,402 |
| Near duplicates, 99% | 201 / 227 | 210 / 203 | 430 / 415 |
| Near duplicates, 1% | 215 / 190 | 223 / 210 | 417 / 387 |

Every compared output was byte-identical. At 1 percent the disjoint Markdown report measured 724 / 755 ms. Near-duplicate comparisons retained index reuse, and location continued to scan independently. These local medians vary with the collection and threshold.

## Paired measurements for repeated pair comparisons

Coverage and overlap reuse a count or rejection when another pair of files shares the same triple indexes and required count. The cache lasts for one collection comparison. Reports still include every qualifying file pair with its exact scores and original byte-identity flag.

The paired benchmark now includes a mixed collection with 56 files drawn from four repeated variants and eight files with distinct suffixes. Variant lengths differ by at most one word. Their shared prefixes put nonidentical pairs on both sides of 70 percent overlap and 82 percent coverage. The benchmark checks every command across the mixed, near-duplicate and disjoint fixtures. Each fixture has 64 files and 250,000 words.

```sh
dart tool/retrieval/compare_collection_builds.dart ./dai-baseline ./dai-candidate 70
dart tool/retrieval/compare_collection_builds.dart ./dai-baseline ./dai-candidate 82
```

| Fixture and threshold | Overlap median ms (before / after) | Coverage median ms (before / after) | Snapshot comparison median ms (before / after) |
| --- | ---: | ---: | ---: |
| Mixed, 70% | 450 / 102 | 391 / 108 | 873 / 198 |
| Mixed, 82% | 379 / 98 | 453 / 102 | 850 / 205 |
| Near duplicates, 70% | 196 / 45 | 199 / 45 | 416 / 100 |
| Disjoint, 82% | 307 / 362 | 331 / 366 | 611 / 615 |

Every compared output was byte-identical. The disjoint timings show the range of variation without repeated indexes. At 70 percent, disjoint overlap measured 371 / 348 ms. The local medians use three runs per command and build. Four additional compiled CLI cases (60 total) check repeated variants at and immediately above the overlap and coverage boundaries.

## Paired measurements for dense document groups

Connected components still contain every direct scored pair and one shortest path for each indirect pair. The initial traversal discovers every member of the component. Later traversals are skipped for members with no indirect destination after them in filename order, and stop once the last required destination is discovered. The original filename tie break and report ordering are unchanged.

To isolate graph traversal from file reading and indexing, use the same [graph benchmark](../../tool/retrieval/benchmark_overlap_groups.dart) source in the preceding and current checkouts. Compile it in each checkout with its own implementation, then run each native executable with the same iteration count.

```sh
dart compile exe tool/retrieval/benchmark_overlap_groups.dart -o groups-benchmark
./groups-benchmark 300
```

The benchmark uses five batches of 300 reports per graph. It prints the median microseconds per report and a SHA-256 checksum of the complete JSON output for each fixture. These local Linux results exclude document indexing and process startup.

| 64-vertex graph | Edges | Before (µs) | After (µs) |
| --- | ---: | ---: | ---: |
| Complete | 2,016 | 5,514 | 672 |
| Nearly complete | 1,897 | 5,723 | 987 |
| Chain | 63 | 2,210 | 1,960 |
| Two complete components | 992 | 1,461 | 303 |

The checksums matched for all four graphs. A preceding run measured a small chain slowdown instead (2,060 / 2,152 µs); the dense improvement was consistent. The standalone tests check shortest distances and filename tie breaks across all 1,024 five-vertex graphs. The new 64-file fixtures test complete and nearly complete graphs, including the direct pair order.

The paired native CLI benchmark also includes a fourth fixture, DENSE: 64 distinct documents with a common long prefix and unique suffixes. At 70 percent, all 2,016 pairs qualify. Re-run all four 250,000-word fixtures with the preceding and current executables:

```sh
dart tool/retrieval/compare_collection_builds.dart ./dai-baseline ./dai-candidate 70
```

All six commands produced byte-identical output across all four fixtures. Full `groups` command medians (three process runs per build) were 51 / 45 ms for near duplicates, 362 / 346 ms for disjoint documents, 107 / 105 ms for mixed variants and 658 / 640 ms for the dense fixture. These end-to-end differences are small relative to timing variation for unchanged commands. The primary evidence is the focused graph benchmark; indexing can dominate full command time.

## Paired measurements for equivalent triple indexes

Overlap and coverage share a read-only index across documents with exactly equal sets of three-word sequences. The existing tokenizer defines the words. Case, punctuation, and line-break changes can produce equivalent sets, as can different orders or repetitions of the same triples. The code checks equal cardinality and confirms full set equality after matching an order-independent fingerprint.

For example, put `alpha beta gamma alpha beta` in one listed file and `BETA, GAMMA ALPHA BETA GAMMA ALPHA` in another. Both contain the same three distinct triples. Compare them with `dai kb overlap DIRECTORY 100`. The pair scores 100 percent and reports `identicalBytes: false`. Use `dai kb locate` with the two filenames to see where the first shared phrase occurs in each original file. Each manifest entry still counts its own words toward the collection limit.

```sh
dart test/knowledge/test_word_triples.dart
dart test/knowledge/test_collection_workflow.dart ./dai-candidate
dart tool/retrieval/compare_collection_builds.dart ./dai-baseline ./dai-candidate 70
```

The NORMALIZED fixture contains 64 byte-distinct files whose capitalization varies. Each file repeats enough of the same word cycle to produce the same triple set. This fixture has 250,000 total words, like the four existing fixtures.

| NORMALIZED command | Before (ms) | After (ms) |
| --- | ---: | ---: |
| Overlap | 540 | 155 |
| Coverage | 616 | 162 |
| Groups | 631 | 158 |
| Markdown report | 646 | 169 |
| Snapshot comparison | 1,199 | 354 |
| Locate | 43 | 47 |

These Linux medians use three alternating trials per build. All six commands returned byte-identical output across all five fixtures. Sampled overlap peak memory for NORMALIZED went from 55,132 to 45,576 KiB. Collections with no equivalent sets still pay for fingerprinting. Disjoint overlap measured 376 / 413 ms, while disjoint coverage measured 440 / 384 ms. Treat these synthetic timings as input-dependent.
