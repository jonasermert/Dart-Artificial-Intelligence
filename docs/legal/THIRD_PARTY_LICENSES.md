# Third-party licenses

## Review on 2027-01-01

The six committed Pub lockfiles contain 39 hosted packages across 43 distinct
name/version pairs, including test dependencies. Review of the linked license
texts found 38 BSD-3-Clause, three Apache-2.0 and two MIT entries. These terms
allow inclusion alongside Apache-2.0 project code if their conditions are met.
See [Apache licensing guidance](https://www.apache.org/legal/resolved.html)
and [Apache-2.0 section 4](../../LICENSE). This inventory does not replace the
original texts or establish the contents of a particular binary.

- [CLI](../../pubspec.lock) and [automation](../../automation/pubspec.lock) resolve the
  same eight hosted packages. [Marketplace](../../marketplace/pubspec.lock) uses
  collection, crypto and typed_data.
- [Desktop](../../desktop/pubspec.lock) uses cupertino_ui 1.1.8 and material_ui
  1.14.0. [Dashboard](../../eval_dashboard/pubspec.lock) uses 1.1.1 and 1.5.0
  respectively. Both resolve the other entries in the first table.
- The [local dart_evals package](../../packages/dart_evals/LICENSE) is first-party.
  The Flutter SDK supplies flutter, flutter_localizations, flutter_test and
  sky_engine. Their lockfile placeholders do not identify an SDK release.
- The [RAG indexer](../../tool/rag_index/pubspec.lock) resolves 21 packages with
  Dart 3.14.4. Ten also appear in the first table at identical versions.
  The second table lists all additional versions. The archive license
  files contain 19 BSD-3-Clause texts and two MIT texts across the graph.

## Hosted package evidence

Links point to the versioned license text. For cupertino_ui 1.1.1,
material_ui 1.5.0 and test_api 0.7.14 the text contains the three BSD
conditions even where the registry badge reports an unknown license.

| Package and version | SPDX |
| --- | --- |
| [async@2.13.1](https://pub.dev/packages/async/versions/2.13.1/license) | BSD-3-Clause |
| [boolean_selector@2.1.2](https://pub.dev/packages/boolean_selector/versions/2.1.2/license) | BSD-3-Clause |
| [characters@1.4.1](https://pub.dev/packages/characters/versions/1.4.1/license) | BSD-3-Clause |
| [clock@1.1.3](https://pub.dev/packages/clock/versions/1.1.3/license) | Apache-2.0 |
| [collection@1.19.1](https://pub.dev/packages/collection/versions/1.19.1/license) | BSD-3-Clause |
| [crypto@3.0.7](https://pub.dev/packages/crypto/versions/3.0.7/license) | BSD-3-Clause |
| [cupertino_ui@1.1.1](https://pub.dev/packages/cupertino_ui/versions/1.1.1/license) | BSD-3-Clause |
| [cupertino_ui@1.1.8](https://pub.dev/packages/cupertino_ui/versions/1.1.8/license) | BSD-3-Clause |
| [fake_async@1.3.3](https://pub.dev/packages/fake_async/versions/1.3.3/license) | Apache-2.0 |
| [ffi@2.2.0](https://pub.dev/packages/ffi/versions/2.2.0/license) | BSD-3-Clause |
| [intl@0.20.3](https://pub.dev/packages/intl/versions/0.20.3/license) | BSD-3-Clause |
| [leak_tracker@11.0.2](https://pub.dev/packages/leak_tracker/versions/11.0.2/license) | BSD-3-Clause |
| [leak_tracker_flutter_testing@3.0.10](https://pub.dev/packages/leak_tracker_flutter_testing/versions/3.0.10/license) | BSD-3-Clause |
| [leak_tracker_testing@3.0.2](https://pub.dev/packages/leak_tracker_testing/versions/3.0.2/license) | BSD-3-Clause |
| [listen@1.0.1](https://pub.dev/packages/listen/versions/1.0.1/license) | BSD-3-Clause |
| [matcher@0.12.20](https://pub.dev/packages/matcher/versions/0.12.20/license) | BSD-3-Clause |
| [material_color_utilities@0.13.0](https://pub.dev/packages/material_color_utilities/versions/0.13.0/license) | Apache-2.0 |
| [material_ui@1.14.0](https://pub.dev/packages/material_ui/versions/1.14.0/license) | BSD-3-Clause |
| [material_ui@1.5.0](https://pub.dev/packages/material_ui/versions/1.5.0/license) | BSD-3-Clause |
| [meta@1.19.0](https://pub.dev/packages/meta/versions/1.19.0/license) | BSD-3-Clause |
| [path@1.9.1](https://pub.dev/packages/path/versions/1.9.1/license) | BSD-3-Clause |
| [source_span@1.10.2](https://pub.dev/packages/source_span/versions/1.10.2/license) | BSD-3-Clause |
| [sqlite3@2.9.4](https://pub.dev/packages/sqlite3/versions/2.9.4/license) | MIT |
| [stack_trace@1.12.2](https://pub.dev/packages/stack_trace/versions/1.12.2/license) | BSD-3-Clause |
| [stream_channel@2.1.4](https://pub.dev/packages/stream_channel/versions/2.1.4/license) | BSD-3-Clause |
| [string_scanner@1.4.1](https://pub.dev/packages/string_scanner/versions/1.4.1/license) | BSD-3-Clause |
| [term_glyph@1.2.2](https://pub.dev/packages/term_glyph/versions/1.2.2/license) | BSD-3-Clause |
| [test_api@0.7.14](https://pub.dev/packages/test_api/versions/0.7.14/license) | BSD-3-Clause |
| [typed_data@1.4.0](https://pub.dev/packages/typed_data/versions/1.4.0/license) | BSD-3-Clause |
| [vector_math@2.4.3](https://pub.dev/packages/vector_math/versions/2.4.3/license) | BSD-3-Clause |
| [vm_service@15.3.0](https://pub.dev/packages/vm_service/versions/15.3.0/license) | BSD-3-Clause |
| [web@1.1.1](https://pub.dev/packages/web/versions/1.1.1/license) | BSD-3-Clause |

### Additional RAG resolutions

| Package and version | SPDX |
| --- | --- |
| [_fe_analyzer_shared@112.0.0](https://pub.dev/packages/_fe_analyzer_shared/versions/112.0.0/license) | BSD-3-Clause |
| [analyzer@14.8.0](https://pub.dev/packages/analyzer/versions/14.8.0/license) | BSD-3-Clause |
| [convert@3.1.2](https://pub.dev/packages/convert/versions/3.1.2/license) | BSD-3-Clause |
| [crypto@3.0.8](https://pub.dev/packages/crypto/versions/3.0.8/license) | BSD-3-Clause |
| [file@7.0.1](https://pub.dev/packages/file/versions/7.0.1/license) | BSD-3-Clause |
| [glob@2.2.0](https://pub.dev/packages/glob/versions/2.2.0/license) | BSD-3-Clause |
| [package_config@3.0.0](https://pub.dev/packages/package_config/versions/3.0.0/license) | BSD-3-Clause |
| [pub_semver@2.2.1](https://pub.dev/packages/pub_semver/versions/2.2.1/license) | BSD-3-Clause |
| [watcher@1.2.1](https://pub.dev/packages/watcher/versions/1.2.1/license) | BSD-3-Clause |
| [web@1.1.2](https://pub.dev/packages/web/versions/1.1.2/license) | BSD-3-Clause |
| [yaml@3.1.4](https://pub.dev/packages/yaml/versions/3.1.4/license) | MIT |

From the repository root, verify the lock and collect the actual SDK and
package license texts for a separately distributed indexer. Keep the output
beside the binary. The collector reads the indexer's own package configuration.

```sh
(cd tool/rag_index && dart pub get --enforce-lockfile)
dart tool/checks/check_licenses.dart
dart tool/packaging/notices.dart build/rag-notices --rag
```


## Distribution checklist

1. Preserve BSD copyright, conditions and disclaimers in source and binary
   materials. Respect the non-endorsement clause. Include the MIT copyright
   and permission notice with copies or substantial portions. For Apache-2.0
   include the license, retain relevant notices and attributions, and mark
   changed upstream files. Do not relicense third-party material.
2. Run `dart tool/checks/check_licenses.dart` at the root after a lockfile change.
   It checks inventory coverage, not legal compatibility. Recheck upstream
   terms and compare the actual build's resolved packages and checksums.
3. Ship the adjacent CLI `*.notices.tar.gz` archive with the executable. The Docker
   build places them under `/usr/share/doc/dai`. Both use
   `dart tool/packaging/notices.dart OUTPUT` after Pub resolution. Check for additional
   upstream attribution files and retain any required texts.
4. Run the [Flutter artifact checks](flutter-licenses.md) and retain
   the generated licenses directory alongside Flutter notices. The IntelliJ
   plugin ZIP includes the project files. The IDE is a build input.
5. The [dashboard WASM check](../../eval_dashboard/tool/setup_sqlite.dart) verifies
   the source-built module against the reviewed digest. See the Flutter
   review for SQLite, the Dart bindings and the pinned WASI toolchain.
6. Follow the [Debian runtime review and source export](runtime-licenses.md)
   for each architecture. Match both manifests before distributing an image.
7. Review separately supplied models, weights, datasets, embedding services,
   external tools and images under their own terms before bundling any of them.
