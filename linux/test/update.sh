#!/bin/bash
# Updates the newest published AppImage to the one just made, the way AppImageUpdate does it:
# parts that didn't change come from the old file. Needs zsync, curl and lighttpd.
set -euo pipefail
cd "$(dirname "$0")/../build/downloads"
name=LapDoc-x86_64.AppImage
try=$(mktemp -d)
cat > "$try/server.conf" <<D
server.document-root = "$PWD"
server.bind = "127.0.0.1"
server.port = 8123
D
lighttpd -D -f "$try/server.conf" &
server=$!
trap 'kill $server; rm -r "$try"' EXIT
curl -fsSL --retry 3 -o "$try/old" "https://github.com/DevadathanBijunath/lapdoc/releases/latest/download/$name"
cd "$try"
zsync -i old -o new "http://127.0.0.1:8123/$name.zsync" | tr '\r' '\n' | tail -3
cmp new "$OLDPWD/$name"
echo "ok  the update gives the new file"
