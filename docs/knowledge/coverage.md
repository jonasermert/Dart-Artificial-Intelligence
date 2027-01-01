# Find short notes inside longer documents

Run this offline against a directory with a sources.json manifest.

```sh
dart agent.dart kb coverage examples/overlap 83
```

The example reports original.md and revised.md. They share five of six distinct three-word phrases on each side, so both percentages round down to 83. At 84 the pair disappears. Files with fewer than three words appear in `tooShort`.

For a containment check, run `dai kb coverage DIRECTORY 100`. If one file says “before rain falls here today” and another says “rain falls here”, their shared phrase covers one of three triples in the longer file and the only triple in the shorter file. The result is 33% and 100%. The pair qualifies because either side can meet the minimum (1–100 inclusive).

Each pair appears once in filename order. Divide `shared` by `leftTriples` or `rightTriples` to obtain the corresponding fraction. The report includes filenames and counts but omits source text. Review names before sharing.

Matching uses the same case-insensitive scanner and 250,000-word collection budget as `kb overlap`. Repeated phrases count once. Coverage does not require the phrases to occur in the same order across files. Use [kb locate](phrase-locations.md) to inspect the first match.
