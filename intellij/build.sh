#!/bin/sh
set -eu
cd "$(dirname "$0")"
: "${IDE_HOME:?Set IDE_HOME to the IntelliJ installation (on macOS the Contents folder)}"
mkdir -p build/classes build/dai/lib
javac --release 21 -proc:none -cp "$IDE_HOME/lib/*:$IDE_HOME/lib/modules/*" -d build/classes src/Ask.java
jar cf build/dai/lib/dai.jar -C build/classes . META-INF/plugin.xml
cp ../LICENSE ../NOTICE ../docs/legal/THIRD_PARTY_LICENSES.md build/dai/
(cd build && zip -qr ../dai-intellij-3.0.0.zip dai)
