#!/bin/sh
# Tests the rules, then makes android/build/LapDoc.apk. Needs a JDK and Android's build tools. No Gradle, no libraries.
set -eu
cd "$(dirname "$0")"
JAVA_HOME=${JAVA_HOME:-/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home}; export JAVA_HOME
SDK=${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}; jar=$(ls -d "$SDK"/platforms/android-36*/android.jar | head -1); tools=$(ls -d "$SDK"/build-tools/3[6-9]* | head -1); src=src/io/github/devadathanbijunath/lapdoc
rm -rf build; mkdir -p build/test build/gen build/classes build/dex build/values
"$JAVA_HOME/bin/javac" -d build/test $src/Facts.java $src/Rules.java test/RulesTest.java; "$JAVA_HOME/bin/java" -cp build/test io.github.devadathanbijunath.lapdoc.RulesTest
echo "<resources><string name=\"built\">$(date +%s)000</string></resources>" > build/values/built.xml      # a phone whose date is before this has the wrong date
"$tools/aapt2" compile --dir res -o build/res.zip; "$tools/aapt2" compile -o build build/values/built.xml 2>/dev/null || { mkdir -p build/r/values; cp build/values/built.xml build/r/values/; "$tools/aapt2" compile --dir build/r -o build/built.zip; }
"$tools/aapt2" link -o build/plain.apk -I "$jar" --manifest AndroidManifest.xml --java build/gen --min-sdk-version 21 --target-sdk-version 36 --version-code "${CODE:-1}" --version-name "${VERSION:-0.1}" build/res.zip $(ls build/built.zip build/*.flat 2>/dev/null)
"$JAVA_HOME/bin/javac" -Xlint:-options -source 8 -target 8 -bootclasspath "$jar:$tools/core-lambda-stubs.jar" -d build/classes $(find src build/gen -name '*.java')
"$tools/d8" --release --min-api 21 --lib "$jar" --output build/dex $(find build/classes -name '*.class')
(cd build/dex && zip -q ../plain.apk classes.dex); "$tools/zipalign" -f -p 4 build/plain.apk build/aligned.apk
key=${KEY:-$HOME/.android/debug.keystore}      # the trial key every Android developer has
"$tools/apksigner" sign --ks "$key" --ks-pass "${KEYPASS:-pass:android}" --min-sdk-version 21 --out build/LapDoc.apk build/aligned.apk
"$tools/apksigner" verify --min-sdk-version 21 build/LapDoc.apk && ls -l build/LapDoc.apk
