#!/bin/sh
# Builds and runs the unit tests. Needs only Apple's Command Line Tools.
set -e
cd "$(dirname "$0")/.."
. scripts/compile.sh
compile_modules .build/test -Onone -enable-testing
if stale .build/test/run Tests Sources/Diagnosis Sources/SystemReader Sources/BunnyMotion; then
  swiftc -sdk "$SDK" -target "$TARGET" -swift-version 5 -Onone -parse-as-library -module-name Tests \
    -I .build/test -L .build/test -lSystemReader -lDiagnosis -lBunnyMotion -o .build/test/run Tests/DiagnosisTests/*.swift
fi
.build/test/run
