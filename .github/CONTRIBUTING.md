# Contributing to dart-agent

Read the [code of conduct](CODE_OF_CONDUCT.md) first. Use the
[private reporting process](SECURITY.md) for security issues.

1. Describe the behavior you want and how to reproduce it with synthetic data.
2. Create a focused branch. For changes to autonomous work, cover both the
   successful path and a refused action. Never use live credentials in tests.
3. Run the SDK checks from the repository root and the tests for the module
   you changed. Include the commands, results and any skipped checks in the PR.

```sh
sh tool/verify.sh --sdk-only
# With the required Dart packages available
dart pub get --enforce-lockfile
sh tool/verify.sh
```

Keep fixtures free of personal paths, customer code, tokens and real prompts.
For dependency changes, include the applicable lockfile and document the source,
version, license and redistribution obligations. Preserve existing attributions.

Only submit work you have permission to contribute. Unless you explicitly
state otherwise, intentional contributions submitted for inclusion are under
[Apache-2.0](../LICENSE), as described in section 5. Identify third-party material
and its terms in your PR. Flag any exceptions before requesting a merge.
