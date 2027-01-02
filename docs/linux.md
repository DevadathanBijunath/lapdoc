# The Linux version

So far it has only been tested automatically, on stand-in screens on GitHub's computers, never on a laptop somebody uses. If something looks wrong on yours, please [open an issue](https://github.com/DevadathanBijunath/lapdoc/issues).

The same idea as on the Mac and Windows: one button, one plain answer, the bunny under the apps that use most, and one safe thing to try. It is written with GTK 4 and JavaScript, and shares its page, bunny and rules with the Windows version.

## What it can and can't do

- It never deletes a file or changes a setting. It can ask an app to close, or open your system monitor or settings. It asks you first.
- When you close an app, you choose between asking it to close normally and force quit. Force quit stops it at once, and LapDoc warns you that unsaved work will be lost.
- Under X11, it can ask any app with a window to close, the same as pressing its X.
- Under Wayland, no app may see or close another app's windows. LapDoc can still ask apps that offer a Quit command to others, as many GNOME apps do, and apps that still use X11. For the rest it tells you to close them yourself.
- "Nothing is wrong right now" and "I'm not sure" are real answers. A reading that failed is never treated as fine.
- It makes no network requests of its own and needs no password to run.

## Install or build it

It needs GTK 4, WebKitGTK 6.0 and GJS. The `.deb` and `.rpm` on [the latest release](https://github.com/DevadathanBijunath/lapdoc/releases/latest) bring them along. Tested on Ubuntu 24.04, Debian 12 and the newest Fedora.

```sh
linux/lapdoc       # straight from this folder
linux/package.sh   # makes the .deb, .rpm and .tar.gz in linux/build/downloads
linux/flatpak.sh   # then the Flatpak
linux/appimage.sh  # and the AppImage, on Debian 12
```

Ubuntu 24.04 and later stop the web view's safety sandbox unless an app is allowed to use it by name. The `.deb` adds that permission for LapDoc only (`/etc/apparmor.d/lapdoc`) and takes it away again when you remove it. Straight from a folder, LapDoc says so there instead of opening.

### The Flatpak

A Flatpak normally runs in a box where it can't see other programs. From in there LapDoc couldn't tell you why your PC is slow, so it asks for permission to look outside. Your software app may warn you about that, and it is right: it is a lot of permission. LapDoc uses it to list the running programs, to read the names and icons of your apps, to ask an app to close, and to open your settings. [host.mjs](../linux/src/host.mjs) holds everything it runs outside the box, and [flatpak.sh](../linux/flatpak.sh) lists every permission with its reason. It has no permission to use the internet.

It is not in the Flathub store.

### The AppImage

It carries GTK, GJS and the web view from Debian 12 with it. Two things are good to know:

- The web view's own safety sandbox can't be used from inside an AppImage, so it is off there. The page shows only LapDoc's own files and can't load anything from the internet. The other downloads keep the sandbox on.
- Your system's updates don't reach the parts inside. `usr/share/doc/INCLUDED.txt` in it lists them with their versions.

[AppImageUpdate](https://github.com/AppImageCommunity/AppImageUpdate) can update it, and downloads only the parts that changed. LapDoc never looks for updates by itself.

If it doesn't open, your system may be missing FUSE. `./LapDoc-x86_64.AppImage --appimage-extract-and-run` works without it.

### Options

- `--example memory` (or `healthy`, `disk`, `busy`, `unsure`, `several`) uses made-up readings.
- `--readings file.json` writes one set of real readings and stops. It lists the programs you have running, so look through it before sharing it.

## Where the numbers come from

| Check | Source | Good to know |
|---|---|---|
| Memory full | `MemAvailable`, and how long apps stood still for memory (`/proc/pressure/memory`) | High use alone is normal. |
| Traffic to swap | `pswpin` and `pswpout` | If apps hardly waited, busy swap is not blamed. |
| Processor | `/proc/stat`, and the time used by each process | |
| Which processes belong to an app | the systemd unit (cgroup) the desktop started it in | Without one, the same program or folder. |
| Memory of each app | `RssAnon` | Shared libraries are left out, so this can be lower than in other tools. |
| Disk almost full | the fuller of your home folder, `/var` and `/` | Read-only systems are skipped. |
| Hot and slowed down | how long the processor held itself back | Only Intel processors report it. |
| Power saver | power-profiles-daemon | |
| Startup apps | the `autostart` folders | Parts of the desktop itself are left out. |

The limits are judgement calls. They are all in `windows/app/rules.js`.

## What it costs to run

Measured on GitHub's Ubuntu 24.04 computers, which have no graphics chip, as a share of one processor:

| | Share of one processor |
|---|---|
| Bunny asleep, waiting | about 10 to 15% |
| Very sick, five things on its head | about 20% |
| Jumping again and again | about 40% |
| Another app in front | about 0% |

It uses up to 400 MB of memory, nearly all of it for the web view and shared with other apps in part.

## Tests

`node linux/test/test.mjs` tests the parts that need no Linux. `linux/test/on-linux.sh` opens the real window on a stand-in screen, drags a stand-in app off the bunny and checks that it closed. GitHub runs both for every change, on Ubuntu, Fedora and Debian, with the same files people download. The Flatpak is tested on Ubuntu, and the AppImage on Ubuntu, Debian, Fedora and Arch, without internet.
