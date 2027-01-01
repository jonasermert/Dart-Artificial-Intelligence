# Flutter and SQLite artifact review

## Local release checks

From the repository root, build the dashboard or package the desktop client
on its target host. Resolve the desktop lock first.

```sh
sh tool/packaging/package_dashboard.sh
(cd desktop && flutter pub get --enforce-lockfile)
sh tool/packaging/package_desktop.sh
```

For an existing build, these checks also write the attribution files.

```sh
dart tool/packaging/flutter_notices.dart web
dart tool/packaging/flutter_notices.dart desktop desktop/build/flutter_assets
sh test/packaging/test_flutter_notices.sh
```

Keep the generated licenses directory with the release. On the web expose
/licenses/ATTRIBUTION.txt and /assets/NOTICES relative to the deployment
root. For desktop the licenses directory sits beside the application to
preserve the signed bundle. Do not remove Flutter's compressed NOTICES.Z.
The check compares package names, not the legal meaning of license texts.

## Evidence from 2027-01-01

The web release and Linux x64 Flutter asset bundle were built with Flutter
3.50.4, Dart 3.14.4 and engine 9cd60c2018612c4602571f959abc20236181c996.
Each notice file listed all 30 hosted package names in its lock, along with
Flutter, Dart, Skia and ICU. The web notices also include dart_evals.
The web build shipped local CanvasKit and skwasm assets. Preserve the SDK
engine license collection. A desktop asset check does not inspect a native
runner or establish the contents of a signed macOS application.

The SDK's MaterialIcons_LICENSE.txt carries [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
Neither generated notice file included that license heading. The packager
copies it explicitly and credits Google. The web icon font was subset to
1,396 bytes. The Linux asset test used the original SDK font. Web fallback
Roboto matched the SDK file byte for byte and ships with its Apache-2.0 text.

## SQLite WASM release build

Release builds use a source-built module. The upstream download used by
`dart tool/setup_sqlite.dart` remains available for development. Its release
metadata did not establish the exact WASI sysroot, so the release check
rejects that binary. The packaging script restores the development file
after Flutter finishes.

Use Debian 13 on x86-64 with Flutter, Dart, Node.js 20+, curl, dpkg-deb,
tar, gzip, xz, coreutils and the shared libraries needed by Debian LLVM 19
and Binaryen (including libz3-4, libzstd1, libxml2, libedit2 and libffi8).
The build runs without installing packages into the host. It checks all
[ten inputs](../../tool/sqlite_wasm/inputs.sha256) before extraction.
The download cache in build/sqlite-inputs can be filled from a trusted
archive using the same filenames and SHA-256 values.

- [SQLite 3.50.4](https://sqlite.org/copyright.html) supplies the public-domain
  amalgamation. The sqlite3.dart 2.9.4 package supplies the MIT glue and
  [optimized, non-cipher target recipe](https://github.com/simolus3/sqlite3.dart/blob/sqlite3-2.9.4/sqlite3/assets/wasm/CMakeLists.txt).
- The compiler uses Clang and LLD 19.1.7 with Debian wasi-libc
  0.0~git20241209.574b88d-2 and libclang-rt-19-dev-wasm32 1:19.1.7-3.
  Binaryen 120-4 evaluates initialization and optimizes the result.
- Ship licenses/sqlite-* with the dashboard. These files include both
  runtime copyright files, their referenced Apache-2.0 and CC0 texts, MIT
  attribution and the input and output manifests. The compiler and optimizer
  executables stay on the build host.
- The [reviewed output](../../tool/sqlite_wasm/output.sha256) was identical in
  separate build directories. The Node smoke test checks the SQLite version,
  opens an in-memory database, runs a query and verifies the result. The
  release script repeats the test on the asset inside build/web.

For an upgrade, review the new source recipe, package licenses and checksums.
Build twice in clean temporary directories, compare the modules, then update
the output manifest, dashboard verifier and version assertions together.
Do not replace an expected digest just because a build failed.
