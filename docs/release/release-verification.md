# Release verification

Run the checks for each artifact you plan to ship from the checkout being
released. These commands create local files and images. They do not publish
a release, sign with a new identity or submit anything for notarization.

## Dart and desktop

```sh
sh tool/verify.sh --sdk-only
(cd tool/rag_index && dart pub get --enforce-lockfile && dart analyze && dart test/test_persist.dart)
(cd desktop && flutter pub get --enforce-lockfile)
sh tool/packaging/package_desktop.sh
```

The desktop command requires Linux x86-64 or macOS on Apple Silicon. It builds
the release, checks the checksum, then unpacks the archive in a temporary
directory and verifies the notices and executable dependencies. On Linux this
includes the runner, application and engine libraries. On macOS it checks
arm64 slices and the signature. Private build success alone does not establish
distribution readiness.

On an Apple Silicon Mac with Xcode, run the additional checks on the final
locally signed, notarized and stapled archive intended for direct distribution.
Supply its actual path as the first argument.

```sh
sh tool/checks/check_desktop_archive.sh "$archive" distribution
```

This additionally runs Gatekeeper assessment and stapled ticket validation.
Preserve the application bundle when packaging. Do not distribute the private
preview as a signed public release. See [Flutter and web notices](../legal/flutter-licenses.md).

## Docker

Run on a native Linux amd64 or arm64 Docker daemon with Buildx and a local
client with tar and sha256sum or shasum. Use a fresh run for each platform.

```sh
sh tool/packaging/package_container.sh
```

The command creates a unique local image tag and runs the existing isolated
Docker smoke suite. It builds the corresponding source target, extracts the
image filesystem from a new stopped container and compares the two manifests.
It checks the actual shared objects, certificates, copyright files and source
archives listed by each Debian source control file. A missing or changed file
fails the run. The temporary container and test volume are removed. The image
and local results remain under the printed tag and output directory.

Keep the verified sources with the image as described in the
[Debian source export guide](../legal/runtime-licenses.md). The extracted root and
rootfs.tar are local verification inputs. Do not publish the entire working
directory. To repeat the comparison on existing local outputs, use

```sh
sh tool/checks/check_runtime_export.sh "$out/root" "$out/sources"
```

A direct execution against staged libraries cannot test Docker isolation,
volumes or the final image configuration. Record the Docker result separately.
