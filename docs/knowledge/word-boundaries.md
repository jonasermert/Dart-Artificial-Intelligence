# Collection word boundaries

The shared CLI and desktop scanner compares sequences of three words. Local term search and evidence previews use the same word recognition. A word starts with a Unicode letter or number and continues through letters, numbers, combining marks, zero-width non-joiner (U+200C) and zero-width joiner (U+200D). Marks and join controls without a preceding word are not words.

For example, the single Hindi word `किताब` does not count as a three-word phrase. The sequence `किताब यहाँ है` can match another occurrence of the same sequence. Accents remain part of the word instead of being silently dropped. Join controls used in Persian and Indic orthography also remain in the token, including trailing joiners. For example, `می‌روم` is a single token and is distinct from its unjoined spelling. Other format controls are not treated as word continuations. The word count limit applies to these tokens.

Try the checks from the repository root:

```sh
dart test/knowledge/test_word_marks.dart
dart compile exe agent.dart -o dai-check
dart test/knowledge/test_collection_workflow.dart ./dai-check
```

These checks include Arabic and Thai text, detached marks, numeric tokens with marks, line locations, accented words and Persian and Indic join controls. Punctuation still separates words. The scanner lowercases text but does not perform Unicode normalization, full case folding or dictionary-based segmentation. Visually identical composed and decomposed strings can therefore compare differently. Languages without explicit word boundaries may require a separate tokenizer.

## Term search versus literal phrase search

`dai kb search DIRECTORY "cafe"` matches the unaccented token, not a decomposed accented token such as `café`. Searching for `क` does not match the larger word `किताब` by itself. Evidence previews use the term search result, so unrelated partial tokens no longer become supporting passages.

`dai kb phrase DIRECTORY "कि"` still performs a literal case-insensitive substring search within each excerpt. This is intentionally different from term search.

## Long lines and evidence locations

A passage contains at most 600 UTF-16 units. If a normal word would cross the window boundary, the scanner starts the next passage at that word. It preserves the original one-based line and zero-based UTF-16 offset and never splits a surrogate pair. A word longer than 600 units cannot become a whole search term inside a passage; its fragments are not scored as terms. A literal substring can still match a fragment, and literal phrases crossing passage boundaries can be missed.

Run `dart test/knowledge/test_search_boundaries.dart` to check accented, Indic and supplementary-plane characters near the window boundary. Previously saved evidence may select different passages after this change; generate a new preview and review its digest before approval.

No collection files are changed by these operations.
