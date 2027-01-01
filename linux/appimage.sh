#!/bin/bash
# Makes linux/build/downloads/LapDoc-x86_64.AppImage: one file with everything in it. Run package.sh first.
#
# This runs on Debian 12, the oldest system that has the web view LapDoc needs. The file then works on
# systems of the same age or newer. It needs: gjs gir1.2-gtk-4.0 gir1.2-webkit-6.0 librsvg2-common
# curl file desktop-file-utils zsync
set -euo pipefail
cd "$(dirname "$0")/build"
id=io.github.devadathanbijunath.LapDoc
libs=/usr/lib/x86_64-linux-gnu
web=$libs/webkitgtk-6.0
dir=$PWD/AppDir
usr=$dir/usr

rm -rf "$dir" tools
mkdir -p "$usr/bin" "$usr/lib/girepository-1.0" "$usr/lib/loaders" "$usr/$(dirname "${web#/usr/}")" \
  "$usr/share/glib-2.0/schemas" "$usr/share/doc" tools

# ---- LapDoc itself

cp -R deb/usr/share/icons deb/usr/share/applications "$usr/share/"
cp -R LapDoc "$usr/share/lapdoc"
rm "$usr/share/lapdoc/apparmor"                # for the .deb only
cp "deb/usr/share/applications/$id.desktop" "$dir/"
cp ../lapdoc.png "$dir/$id.png"
ln -s "$id.png" "$dir/.DirIcon"

# ---- the programs it needs

cp /usr/bin/gjs-console "$usr/bin/"
cp -R "$web" "$usr/${web#/usr/}"
cp $libs/girepository-1.0/*.typelib $libs/gjs/girepository-1.0/*.typelib "$usr/lib/girepository-1.0/"
cp $libs/gdk-pixbuf-2.0/2.10.0/loaders/libpixbufloader-svg.so "$usr/lib/loaders/"
cp /usr/share/glib-2.0/schemas/org.gtk.gtk4.*.xml "$usr/share/glib-2.0/schemas/"
$libs/glib-2.0/glib-compile-schemas "$usr/share/glib-2.0/schemas"
$libs/gdk-pixbuf-2.0/gdk-pixbuf-query-loaders "$usr/lib/loaders/libpixbufloader-svg.so" |
  sed "s|$usr/|./|" > "$usr/lib/loaders/loaders.cache"

# ---- the libraries they need
#
# Every desktop has these already, and its own fit its graphics and fonts better.
# HarfBuzz isn't one of them: Ubuntu 22.04 has one that is too old for this GTK.
# The names follow https://github.com/AppImage/pkg2appimage/blob/master/excludelist
own='ld-linux.*|libc|libm|libdl|libpthread|librt|libresolv|libutil|libstdc\+\+|libgcc_s'
own+='|libX11|libX11-xcb|libxcb|libxcb-(dri2|dri3|present|sync|randr|xfixes)|libxshmfence'
own+='|libwayland-client|libGL.*|libEGL|libOpenGL|libdrm.*|libgbm'
own+='|libfontconfig|libfreetype|libfribidi|libexpat|libz|libzstd|libuuid|libcom_err|libgpg-error'
find "$usr/bin" "$usr/lib" -type f \( -perm -u+x -o -name '*.so*' \) -print0 |
  xargs -0 ldd 2>/dev/null > tools/ldd.txt || true
ldd $libs/libwebkitgtk-6.0.so.4 $libs/libgtk-4.so.1 $libs/libgjs.so.0 >> tools/ldd.txt
printf '%s\n' "$libs/libwebkitgtk-6.0.so.4" "$libs/libgtk-4.so.1" "$libs/libgjs.so.0" > tools/libs.txt
awk '$2 == "=>" && $3 ~ /^\// { print $3 }' tools/ldd.txt >> tools/libs.txt
sort -u tools/libs.txt | grep -vE "/($own)\.so" > tools/copied.txt
echo "Left to the computer:"; sort -u tools/libs.txt | grep -E "/($own)\.so"
while read -r lib; do cp -L "$lib" "$usr/lib/"; done < tools/copied.txt

# The web view starts its helpers from a fixed place. This makes that place count from the folder
# AppRun starts in. Both texts are equally long, so nothing else in the file moves.
LC_ALL=C sed -i "s|$web|././${web#/usr}|g" "$usr/lib/libwebkitgtk-6.0.so.4"
LC_ALL=C grep -qa "\./\.//lib/x86_64-linux-gnu/webkitgtk-6.0" "$usr/lib/libwebkitgtk-6.0.so.4"

# Whose work all of this is, and which versions.
{ cat tools/copied.txt; echo /usr/bin/gjs-console; echo $web/WebKitWebProcess; } |
  while read -r file; do
    dpkg -S "$file" 2>/dev/null || dpkg -S "$(realpath "$file")" 2>/dev/null ||
      dpkg -S "${file#/usr}" 2>/dev/null || echo "unknown: $file" >&2
  done | cut -d: -f1 | sort -u > tools/packages.txt
while read -r name; do
  mkdir -p "$usr/share/doc/$name"
  cp -L "/usr/share/doc/$name/copyright" "$usr/share/doc/$name/"
done < tools/packages.txt
{
  echo "These parts come from Debian 12 packages. Their source code: https://snapshot.debian.org"
  echo "In libwebkitgtk-6.0.so.4 the folder of its helpers was changed, and nothing else."
  # shellcheck disable=SC2046
  dpkg-query -W -f '${Package} ${Version} (source: ${source:Package} ${source:Version})\n' $(cat tools/packages.txt)
} > "$usr/share/doc/INCLUDED.txt"

# ---- how it starts

cat > "$dir/AppRun" <<'D'
#!/bin/sh
# The settings below are for LapDoc only. src/desktop.mjs takes them away from the apps it opens.
usr=${APPDIR:-$(dirname "$(readlink -f "$0")")}/usr
export LAPDOC_APPIMAGE=1
export LD_LIBRARY_PATH="$usr/lib" GI_TYPELIB_PATH="$usr/lib/girepository-1.0"
export GSETTINGS_SCHEMA_DIR="$usr/share/glib-2.0/schemas" GDK_PIXBUF_MODULE_FILE="$usr/lib/loaders/loaders.cache"
export GIO_MODULE_DIR="$usr/lib/none"          # the computer's own modules may not fit these libraries
export GSK_RENDERER=cairo WEBKIT_DISABLE_DMABUF_RENDERER=1
export XDG_DATA_DIRS="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}:$usr/share"
# The web view's own safety box can't be used from inside an AppImage.
# The page shows only LapDoc's own files, and can't load anything from the internet.
export WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1
export OWD="${OWD:-$PWD}"
cd "$usr" || exit 1                            # the web view looks for its helpers from here
exec bin/gjs-console -m "$usr/share/lapdoc/lapdoc" "$@"
D
chmod 755 "$dir/AppRun"

# ---- one file

fetch() {                                      # name, address, what it must be
  curl -fsSL --retry 3 -o "tools/$1" "$2"
  echo "$3  tools/$1" | sha256sum -c -
}
fetch appimagetool https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage \
  ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
fetch runtime https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 \
  2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
chmod 755 tools/appimagetool

# Where AppImageUpdate finds newer versions. The .zsync file lists the parts of the new file, so that
# only the changed ones are downloaded. Every release needs both files. LapDoc itself never looks.
name=LapDoc-x86_64.AppImage
updates="gh-releases-zsync|DevadathanBijunath|lapdoc|latest|$name.zsync"
ARCH=x86_64 tools/appimagetool --appimage-extract-and-run --no-appstream --runtime-file tools/runtime \
  --updateinformation "$updates" "$dir" "downloads/$name"
[ "$("downloads/$name" --appimage-updateinformation)" = "$updates" ]
(cd downloads && rm -f "$name.zsync" && zsyncmake -u "$name" "$name")
rm -f "$name.zsync"                            # appimagetool may leave its own here
du -sh "$dir"; ls -l downloads/"$name"*
