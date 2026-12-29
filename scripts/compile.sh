# Shared by build-app.sh and test.sh. Calls the compiler directly, so it works
# even where the Swift package tool is missing or broken.
# usage: compile_modules <output folder> <extra swiftc flags>

# The SDK that matches the installed compiler. Set SDK=... to choose another.
if [ -z "$SDK" ]; then
  SDK="$(xcode-select -p)/SDKs/MacOSX.sdk"
  [ -d "$SDK" ] || SDK="$(xcrun --sdk macosx --show-sdk-path)"
fi
TARGET="$(uname -m)-apple-macosx14.0"

# true when the output is missing or older than any of the inputs
stale() { out="$1"; shift; [ ! -e "$out" ] || [ -n "$(find "$@" -newer "$out" -print | head -1)" ]; }

compile_modules() {
  OUT="$1"; shift
  mkdir -p "$OUT"
  DEPS="scripts/compile.sh"
  for M in Diagnosis SystemReader BunnyMotion; do
    DEPS="$DEPS Sources/$M"
    stale "$OUT/lib$M.a" $DEPS || continue
    swiftc -sdk "$SDK" -target "$TARGET" -swift-version 5 -j 2 -I "$OUT" "$@" \
      -parse-as-library -emit-module -emit-library -static -module-name "$M" \
      -emit-module-path "$OUT/$M.swiftmodule" -o "$OUT/lib$M.a" Sources/$M/*.swift
  done
}
