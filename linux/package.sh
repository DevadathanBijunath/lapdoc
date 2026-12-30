#!/bin/sh
# Makes linux/build/downloads: a .deb for Ubuntu, Debian and Mint, an .rpm for Fedora, and a .tar.gz for everything else.
# Needs dpkg-deb, and rpmbuild for the .rpm.
set -eu
cd "$(dirname "$0")"; version=${1:-0.6.0}; id=io.github.devadathanbijunath.LapDoc; root=build/deb
rm -rf build; mkdir -p build/downloads "$root/DEBIAN" "$root/usr/bin" "$root/usr/share/lapdoc/app" "$root/usr/share/applications" "$root/usr/share/icons/hicolor/256x256/apps" "$root/usr/share/doc/lapdoc"
cp -R lapdoc src "$root/usr/share/lapdoc/"; cp ../windows/app/* ../bunny/bunny.js "$root/usr/share/lapdoc/app/"
cp lapdoc.png "$root/usr/share/icons/hicolor/256x256/apps/$id.png"; cp ../LICENSE "$root/usr/share/doc/lapdoc/copyright"
printf '#!/bin/sh\nexec gjs -m /usr/share/lapdoc/lapdoc "$@"\n' > "$root/usr/bin/lapdoc"; chmod 755 "$root/usr/bin/lapdoc"
cat > "$root/usr/share/applications/$id.desktop" <<D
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
cp apparmor "$root/usr/share/lapdoc/apparmor"
cat > "$root/DEBIAN/postinst" <<'D'
#!/bin/sh
set -e
if [ "$1" = configure ] && [ -e /etc/apparmor.d/abi/4.0 ]; then
  cp /usr/share/lapdoc/apparmor /etc/apparmor.d/lapdoc
  if command -v apparmor_parser >/dev/null && [ -d /sys/kernel/security/apparmor ]; then apparmor_parser -r /etc/apparmor.d/lapdoc || true; fi
fi
D
cat > "$root/DEBIAN/prerm" <<'D'
#!/bin/sh
set -e
if [ "$1" = remove ] && [ -e /etc/apparmor.d/lapdoc ]; then
  if command -v apparmor_parser >/dev/null; then apparmor_parser -R /etc/apparmor.d/lapdoc 2>/dev/null || true; fi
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
mkdir -p "build/LapDoc"; cp -R "$root/usr/share/lapdoc/." build/LapDoc/; cp lapdoc.png ../LICENSE build/LapDoc/; tar -czf build/downloads/LapDoc-Linux.tar.gz -C build LapDoc
if command -v rpmbuild >/dev/null; then
  mv "$root/DEBIAN" build/DEBIAN; rm "$root/usr/share/lapdoc/apparmor"      # Fedora doesn't have the block this is for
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
  rpmbuild -bb --define "_topdir $PWD/build/rpm" --define "_binary_payload w9.gzdio" build/lapdoc.spec >/dev/null
  cp build/rpm/RPMS/noarch/*.rpm build/downloads/LapDoc-Linux.rpm
fi
ls -l build/downloads
