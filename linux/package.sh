#!/bin/sh
# Makes linux/build/downloads:
#   LapDoc-Linux.deb      for Ubuntu, Debian and Mint
#   LapDoc-Linux.rpm      for Fedora
#   LapDoc-Linux.tar.gz   for everything else
# Needs dpkg-deb, and rpmbuild for the .rpm. flatpak.sh and appimage.sh make the other two downloads.
set -eu
cd "$(dirname "$0")"
version=${1:-0.7.0}
id=io.github.devadathanbijunath.LapDoc

# ---- the files, where they will be on the computer

root=build/deb
share=$root/usr/share
icons=$share/icons/hicolor/256x256/apps
rm -rf build
mkdir -p build/downloads "$root/DEBIAN" "$root/usr/bin" "$share/lapdoc/app" \
  "$share/applications" "$icons" "$share/doc/lapdoc"
cp -R lapdoc src "$share/lapdoc/"
cp ../windows/app/* ../bunny/bunny.js "$share/lapdoc/app/"      # the page is the one Windows uses
cp apparmor "$share/lapdoc/apparmor"
cp lapdoc.png "$icons/$id.png"
cp ../LICENSE "$share/doc/lapdoc/copyright"

cat > "$root/usr/bin/lapdoc" <<'D'
#!/bin/sh
exec gjs -m /usr/share/lapdoc/lapdoc "$@"
D
chmod 755 "$root/usr/bin/lapdoc"

cat > "$share/applications/$id.desktop" <<D
[Desktop Entry]
Type=Application
Name=LapDoc
Comment=Why is my PC slow?
Exec=lapdoc
Icon=$id
Categories=Utility;System;
Keywords=slow;memory;processor;bunny;
StartupNotify=true
StartupWMClass=$id
D

# ---- the .deb

# Newer Ubuntu only lets an app sandbox its page when it has a permission for it.
# These two scripts add and remove that.
cat > "$root/DEBIAN/postinst" <<'D'
#!/bin/sh
set -e
if [ "$1" = configure ] && [ -e /etc/apparmor.d/abi/4.0 ]; then
  cp /usr/share/lapdoc/apparmor /etc/apparmor.d/lapdoc
  if command -v apparmor_parser >/dev/null && [ -d /sys/kernel/security/apparmor ]; then
    apparmor_parser -r /etc/apparmor.d/lapdoc || true
  fi
fi
D
cat > "$root/DEBIAN/prerm" <<'D'
#!/bin/sh
set -e
if [ "$1" = remove ] && [ -e /etc/apparmor.d/lapdoc ]; then
  if command -v apparmor_parser >/dev/null; then
    apparmor_parser -R /etc/apparmor.d/lapdoc 2>/dev/null || true
  fi
  rm -f /etc/apparmor.d/lapdoc
fi
D
chmod 755 "$root/DEBIAN/postinst" "$root/DEBIAN/prerm"

cat > "$root/DEBIAN/control" <<D
Package: lapdoc
Version: $version
Architecture: all
Maintainer: Devadathan <144796066+DevadathanBijunath@users.noreply.github.com>
Depends: gjs (>= 1.72), gir1.2-gtk-4.0, gir1.2-webkit-6.0
Section: utils
Priority: optional
Homepage: https://github.com/DevadathanBijunath/lapdoc
Description: Tells you in plain words why your PC is slow
 A bunny carries the apps that use most of your PC. Drag one off to ask it
 to close. It never force quits, deletes a file or changes a setting.
D
dpkg-deb --build --root-owner-group "$root" build/downloads/LapDoc-Linux.deb

# ---- the .tar.gz: one folder to run from anywhere

mkdir -p build/LapDoc
cp -R "$share/lapdoc/." build/LapDoc/
cp lapdoc.png ../LICENSE build/LapDoc/
tar -czf build/downloads/LapDoc-Linux.tar.gz -C build LapDoc

# ---- the .rpm

if command -v rpmbuild >/dev/null; then
  mv "$root/DEBIAN" build/DEBIAN
  rm "$share/lapdoc/apparmor"      # Fedora doesn't have the block this is for
  cat > build/lapdoc.spec <<D
Name: lapdoc
Version: $version
Release: 1
Summary: Tells you in plain words why your PC is slow
License: MIT
URL: https://github.com/DevadathanBijunath/lapdoc
BuildArch: noarch
AutoReqProv: no
Requires: gjs, gtk4, webkitgtk6.0
%description
A bunny carries the apps that use most of your PC. Drag one off to ask it
to close. It never force quits, deletes a file or changes a setting.
%install
cp -a $PWD/$root/. %{buildroot}/
%files
/usr/bin/lapdoc
/usr/share/lapdoc
/usr/share/applications/$id.desktop
/usr/share/icons/hicolor/256x256/apps/$id.png
/usr/share/doc/lapdoc
D
  rpmbuild -bb --define "_topdir $PWD/build/rpm" --define "_binary_payload w9.gzdio" \
    build/lapdoc.spec >/dev/null
  cp build/rpm/RPMS/noarch/*.rpm build/downloads/LapDoc-Linux.rpm
fi
ls -l build/downloads
