# The Linux version

**Not released yet.** So far it has only been tried on stand-in screens on GitHub's computers, never on a laptop somebody uses.

The same idea as on the Mac and Windows: one button, one plain answer, the bunny under the apps that use most, and one safe thing to try. It is written with GTK 4 and JavaScript, and shares its page, bunny and rules with the Windows version.

## What it can and can't do

- It never force quits, deletes a file or changes a setting. It can ask an app to close, or open your system monitor or settings. It asks you first.
- Under X11, it can ask any app with a window to close, the same as pressing its X.
- Under Wayland, no app may see or close another app's windows. LapDoc can still ask apps that offer a Quit command to others, as many GNOME apps do, and apps that still use X11. For the rest it tells you to close them yourself.
- "Nothing is wrong right now" and "I'm not sure" are real answers. A reading that failed is never treated as fine.
- It makes no network requests of its own and needs no password to run.

## Try it

It needs GTK 4, WebKitGTK 6.0 and GJS: Ubuntu 24.04, Debian 12, Fedora 39 or newer should have them.

```sh
linux/package.sh                              # makes linux/build/lapdoc_0.5.0_all.deb and LapDoc-Linux.tar.gz
sudo apt install ./linux/build/lapdoc_*.deb   # Ubuntu, Debian, Mint
linux/lapdoc                                  # or straight from this folder
```

Ubuntu 24.04 and later stop the web view's safety sandbox unless an app is allowed to use it by name. The `.deb` adds that permission for LapDoc only (`/etc/apparmor.d/lapdoc`) and takes it away again when you remove it. Straight from the folder, LapDoc says so instead of opening there.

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

`node linux/test/test.mjs` tests the parts that need no Linux. `linux/test/on-linux.sh` opens the real window on a stand-in screen, drags a stand-in app off the bunny and checks that it closed. GitHub runs both for every change, on Ubuntu, Fedora and Debian.
