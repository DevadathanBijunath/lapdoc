#!/bin/sh
# Makes linux/build/downloads/LapDoc-Linux.flatpak. Run package.sh first. Needs flatpak.
#
# GTK, the web view and GJS come from GNOME's runtime, which Flatpak fetches from Flathub when needed.
set -eu
cd "$(dirname "$0")/build"
id=io.github.devadathanbijunath.LapDoc
runtime=50
app=flatpak/app

rm -rf flatpak
mkdir -p "$app/files/bin" "$app/files/share/doc" "$app/var"
# What "flatpak build-init" would write. That needs a gigabyte of tools, and there is nothing to compile here.
cat > "$app/metadata" <<D
[Application]
name=$id
runtime=org.gnome.Platform/x86_64/$runtime
sdk=org.gnome.Sdk/x86_64/$runtime
D
cp -R deb/usr/share/applications deb/usr/share/icons "$app/files/share/"
cp -R deb/usr/share/doc/lapdoc "$app/files/share/doc/"
cp -R LapDoc "$app/files/share/lapdoc"
rm "$app/files/share/lapdoc/apparmor"          # for the .deb only
cat > "$app/files/bin/lapdoc" <<'D'
#!/bin/sh
exec gjs -m /app/share/lapdoc/lapdoc "$@"
D
chmod 755 "$app/files/bin/lapdoc"

# What LapDoc may do outside its box. An app can't tell why a computer is slow from inside one, so this is a lot:
#   org.freedesktop.Flatpak  run commands outside, to list the running programs and open your settings
#   session-bus              ask an app to quit
#   x11                      find open windows, and ask them to close
#   the :ro folders          names and icons of apps, and what starts by itself. Only for reading.
# Saving a picture needs none of these: the desktop's own save window gives LapDoc that one file.
# There is no --share=network: this version can't reach the internet.
flatpak build-finish "$app" --command=lapdoc \
  --share=ipc --socket=x11 --socket=wayland --device=dri \
  --socket=session-bus --talk-name=org.freedesktop.Flatpak \
  --system-talk-name=org.freedesktop.UPower.PowerProfiles --system-talk-name=net.hadess.PowerProfiles \
  --filesystem=host-os:ro --filesystem=host-etc:ro \
  --filesystem=/var/lib/flatpak/exports:ro --filesystem=/var/lib/flatpak/app:ro \
  --filesystem=/var/lib/snapd/desktop:ro --filesystem=/snap:ro \
  --filesystem='~/.local/share/flatpak/exports:ro' --filesystem='~/.local/share/flatpak/app:ro' \
  --filesystem='~/.local/share/applications:ro' --filesystem='~/.local/share/icons:ro' \
  --filesystem='~/.config/autostart:ro'
flatpak build-export --arch=x86_64 flatpak/repo "$app" stable
flatpak build-bundle --arch=x86_64 --runtime-repo=https://dl.flathub.org/repo/flathub.flatpakrepo \
  flatpak/repo downloads/LapDoc-Linux.flatpak $id stable
ls -l downloads/LapDoc-Linux.flatpak
