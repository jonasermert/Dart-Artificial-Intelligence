# Locate shared wording offline

This command is available on the development branch after the v132 preview. Start with the [overlap report](../versions/v132.md), then pick two different filenames from the same manifest.

```sh
dart agent.dart kb overlap examples/overlap 70
dart agent.dart kb locate examples/overlap original.md revised.md
```

The example returns `{"found":true,"leftLine":1,"rightLine":1}`. Open the files at the reported lines to inspect the wording locally.

- Search in the order of the left file. For its first matching three-word phrase, return the earliest occurrence on the right. Swapping the arguments can select another phrase.
- Lines start at one and refer to the first word, even if a phrase spans multiple lines. Blank lines count. The comparison uses the same lowercase letter and number tokens as the overlap report.
- No common phrase, including when either file has fewer than three words, gives `{"found":false,"leftLine":null,"rightLine":null}`.
- The result contains no filenames, text or word identifiers. The command arguments still contain filenames and may be recorded in shell history.
- Use exact listed filenames. The command validates the collection and limits the selected pair to 250,000 words combined. No model or external service is involved.

Run `dart test/knowledge/test_word_triples.dart` for the standalone scanner checks and `dart test/knowledge/test_overlap.dart` for command integration.
