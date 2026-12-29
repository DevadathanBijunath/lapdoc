#!/bin/sh
# Builds "build/LapDoc.app". Needs only Apple's Command Line Tools.
set -e
cd "$(dirname "$0")/.."
. scripts/compile.sh
compile_modules .build/app -O -wmo
APP="${APP:-build/LapDoc.app}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -sdk "$SDK" -target "$TARGET" -swift-version 5 -O -wmo -parse-as-library -module-name LapDoc \
  -I .build/app -L .build/app -lSystemReader -lDiagnosis -lBunnyMotion \
  -o "$APP/Contents/MacOS/LapDoc" Sources/LapDoc/*.swift
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"
