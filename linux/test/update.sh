#!/bin/bash
# Updates the newest published AppImage to a new one with zsync2, which AppImageUpdate uses too.
# Parts that didn't change must come from the old file. Needs curl and lighttpd.
#   update.sh folder      the folder has the new AppImage and its .zsync file
set -euo pipefail
new=$(realpath "$1")
name=LapDoc-x86_64.AppImage
try=$(mktemp -d)
cd "$try"
fetch() { curl -fsSL --retry 3 -o "$1" "https://github.com/$2"; }
fetch old "DevadathanBijunath/lapdoc/releases/latest/download/$name"
fetch zsync2 AppImageCommunity/zsync2/releases/download/2.0.0-alpha-1-20250926/zsync2-93-fc62ae7-x86_64.AppImage
echo "d2001049bf7d22fa85fff2c6096b0c7b7ec398e0e67cdb20cc59c6c51435a361  zsync2" | sha256sum -c -
chmod 755 zsync2

cat > server.conf <<D
server.document-root = "$new"
server.bind = "127.0.0.1"
server.port = 8123
D
/usr/sbin/lighttpd -D -f server.conf &
server=$!
trap 'kill $server; rm -r "$try"' EXIT
sleep 1

timeout 120 ./zsync2 --appimage-extract-and-run -i old -o updated "http://127.0.0.1:8123/$name.zsync" > log 2>&1 ||
  { tr '\r' '\n' < log | tail -20; exit 1; }
tr '\r' '\n' < log | grep -v '%' | tail -12
cmp updated "$new/$name"
echo "ok  the update gives the new file"
