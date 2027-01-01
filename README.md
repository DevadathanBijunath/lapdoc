# LapDoc

### See what's squashing your laptop.

**Why is my laptop slow?** Press one button, wait a few seconds, and get one plain answer with one safe thing to try.

![Apps fall onto a bunny and squash it. Dragging Safari off lets it jump up again.](docs/demo.gif)

For Mac, Windows 11 and Linux, with a [version for Android phones](#android) too. The apps using most of your laptop land on the bunny. Bigger means it uses more. Drag one off to close it.

(The pictures use example readings.)

- **One answer first.** It names the main problem, says why in a sentence, and gives you one button. Everything else is folded away until you click.
- **Honest.** "Nothing is wrong right now" and "I'm not sure" are real answers. It says how sure it is, and lists what it could not check.
- **Safe.** It never deletes files. It can open the right settings page, or ask an app to quit normally, and it always asks you first. If the app is still open after that, you can choose to force quit it. LapDoc warns you that unsaved work will be lost, and asks once more.
- **It checks its own advice.** When an app you dragged off has closed, it measures again instead of assuming that helped.
- **It can keep watch (Mac only for now).** Turn on "Tell me when it's slow" and the bunny pops up on your screen, but only when it's urgent. Tap or throw the app on its head and say yes, and the bunny kicks it out. It is off unless you turn it on.
- **Private.** It works offline. No account, no tracking.

![The Mac window with one answer, one button and "2 more things" folded away](docs/memory.png)

You can save the answer as a picture:

![A result card with a squashed bunny under five things](docs/card.png)

You can leave out which apps you have open.

The keyboard works too: ⌘Return presses the main button, ⌘E opens the other problems, ⌘D opens the details and ⌘S saves the picture. On Windows and Linux, use Ctrl instead of ⌘.

## Download

All of them are on [the latest release](https://github.com/DevadathanBijunath/lapdoc/releases/latest).

### Windows 11

![The Windows version with its answer](docs/windows.png)

1. Get `LapDoc-Windows.zip`, right-click it and choose **Extract All**. Keep the files together.
2. Open `LapDoc.exe` in the new folder. Nothing gets installed.
3. Windows may warn you the first time, because the app is not signed with a paid certificate. If you trust it, choose **More info**, then **Run anyway**. If Smart App Control is on, Windows may block it completely. Leave that protection on.

So far it has only been tested on one laptop, a Dell with Windows 11 Pro. [More about the Windows version](docs/windows.md).

### Mac

For Macs with Apple silicon (M1 or later) and macOS 14 or later:

1. Get `LapDoc.zip` and open it.
2. Move LapDoc to your Applications folder and open it.
3. macOS will block it the first time, because the app is not signed with a paid Apple developer account. If you trust it, go to **System Settings → Privacy & Security** and choose **Open Anyway**. If you'd rather not, build it yourself from the code below.

So far it has only been tested on one Mac, running macOS 26. If something looks wrong on yours, please [open an issue](https://github.com/DevadathanBijunath/lapdoc/issues).

### Linux

![The Linux version with its answer](docs/linux.png)

- **Ubuntu 24.04 or later, Debian 12 or later:** get `LapDoc-Linux.deb` and open it with your software app, or run `sudo apt install ./LapDoc-Linux.deb`.
- **Fedora:** get `LapDoc-Linux.rpm` and open it with your software app, or run `sudo dnf install ./LapDoc-Linux.rpm`.
- **Any Linux with Flatpak:** get `LapDoc-Linux.flatpak` and open it with your software app, or run `flatpak install --user ./LapDoc-Linux.flatpak`. The first time, Flatpak also fetches GNOME's shared parts from Flathub, unless you already have them.
- **One file, nothing to install:** get `LapDoc-x86_64.AppImage`, allow it to run (usually right-click → **Properties**, then the switch for running it as a program) and open it. It is bigger, because everything it needs is inside. It works on Ubuntu 22.04 and other systems from about 2022 or newer.
- **Something else:** get `LapDoc-Linux.tar.gz`, unpack it and run `./lapdoc` inside. It needs GJS, GTK 4 and WebKitGTK 6.0.

If one of the first two fits your system, take that one. The Flatpak and the AppImage are for PCs with an Intel or AMD processor (x86-64).

Many newer Linux desktops use Wayland, which doesn't let one app close another's windows. There, LapDoc can only ask some apps to quit. For the rest, it tells you to close them yourself.

This is the newest version. So far it has only been tested automatically, on GitHub's Linux computers, not on a laptop somebody uses. If something looks wrong on yours, please [open an issue](https://github.com/DevadathanBijunath/lapdoc/issues). [More about the Linux version](docs/linux.md).

### Android

![The Android version: the start, an answer, and the page that makes a phone faster](docs/android.png)

For phones where apps close by themselves or everything is slow. Android 5 or newer.

1. On the phone, get `LapDoc-Android.apk` and open it.
2. Android asks whether your browser may install apps. Allow it if you trust LapDoc.
3. Google Play Protect may warn you, because LapDoc is not in the Play Store.

It finds the main problem, helps with an app that keeps closing, and shows settings that can make the phone faster. So far it has only been tested on one phone, a Samsung with Android 12. [More about the Android version](docs/android.md).

## Build it yourself

On Windows 11, this uses the compiler that comes with Windows:

```powershell
powershell -ExecutionPolicy Bypass -File windows\build.ps1
```

On Linux there is nothing to build: run `linux/lapdoc`. `linux/package.sh` makes the download files, and `linux/flatpak.sh` and `linux/appimage.sh` make the other two.

The rest of this page is about the Mac version. You need macOS 14 or later and Apple's free Command Line Tools (`xcode-select --install`). Xcode is not needed.

```sh
./scripts/build-app.sh
open build/LapDoc.app
```

The same answer in a terminal:

```sh
build/LapDoc.app/Contents/MacOS/LapDoc --print
```

Add `--json` to see the raw readings, or `--card result.png` to save the picture. Add `--example memory` (or `healthy`, `disk`, `busy`, `unsure`, `several`) to use made-up readings.

## Test it

```sh
./scripts/test.sh
```

## What it checks

| Check | Where the number comes from |
|---|---|
| Memory full | macOS memory pressure, and how much is moving to and from swap right now |
| One app using the processor, or too many things at once | processor time used by each process during the check |
| Short burst, or busy for hours | that process's total processor time, compared with how long it has been open |
| Browser with a lot open | number of page processes, and their memory |
| Disk almost full | free space, as Finder counts it |
| Hot and slowed down | the heat level macOS reports |
| Low Power Mode | the macOS setting |
| Sorting files or photos | processor time used by Spotlight and photo analysis |
| Long time since restart | time since the Mac started |
| Many startup helpers | launch files installed by other apps |
| Small or older Mac | only mentioned when it is the limit right now, never as the main answer |

## What it cannot tell you

- It can only say whether a program has been busy for long when the numbers are clear. Otherwise it says nothing about it.
- It only sees the seconds it watches. If the Mac is slow now and then, run it while it is slow.
- It cannot see a slow internet connection or a failing disk.
- It cannot read the Login Items list, so it may count too few startup helpers.
- Safari's page processes belong to macOS, not to Safari, so Safari's memory is undercounted.
- The limits it uses are judgement calls. They are in `Sources/Diagnosis/Diagnoser.swift` and `Rules.swift`.

## How it is built

New to the code? [How LapDoc works](docs/how-it-works.md) follows one check from the button to the answer, and shows how to add your own.

- `Sources/Diagnosis`: the rules. No system calls, so tests can use made-up readings.
- `Sources/SystemReader`: reads the Mac. Changes nothing.
- `Sources/BunnyMotion`: how the bunny moves and how things pile up on it. Physics only, no drawing. The tests compare it with exact poses from the original design.
- `bunny`: the original web version of the bunny. The Mac app is a port of it, and the Windows and Linux apps use it directly.
- `windows`: the [Windows version](docs/windows.md). Linux shares its page, `windows/app`.
- `linux`: the [Linux version](docs/linux.md), with GTK and JavaScript.
- `android`: the [Android version](docs/android.md), in plain Java.
- `Sources/LapDoc`: the window, the drawing, the result card and `--print`.

## Keeping watch

Mac only for now. LapDoc must be open, but its window can be closed. Watching is done in three steps, and each runs only when the one before asks for it:

1. **A glance** every 30 seconds at a few numbers macOS already keeps. On the Mac it was tested on, this used about 0.2% of one processor core.
2. **One full check**, when it has looked slow for three minutes without a break, so a short burst is ignored.
3. **A closer look at the browser**, only when a browser is the main problem. If one page stands out, it says how much that page uses. macOS doesn't say which tab that is, so in Chrome and Firefox it tells you where to look.

If it is urgent and one of your apps is to blame, the bunny comes to the bottom of your screen with your biggest apps on its head. It leaves when things are better, when you say no, when you press its ×, or after a minute if you ignore it. It stays away from full-screen apps. For trouble that no app can be kicked out for, such as a full disk, a small card appears instead.

Memory that is only a little short is not urgent, so it says nothing. After a visit or a card, it stays quiet for an hour, and for six hours about the same thing. It never closes anything by itself.

To see a visit with made-up readings: `LapDoc --example memory --desktop`. A card: `LapDoc --example disk --notice`. To try watching without the wait: `LapDoc -watchInBackground YES --watch-fast`.

## What is on the bunny

Up to five things: open apps and programs that use at least 3% of the memory or 15% of the processor, and the disk if it is nearly full. The area of each one follows the reading, between a smallest size you can see and a largest that fits. Parts of macOS are left out because you can't do anything about them. A cardboard box is a program without a window, which the app won't try to quit.

## The bunny

It sleeps until you ask for a check, and its ears drop as the Mac gets worse. Move the pointer and it watches you. Tap it, or grab it and pull.

An app about slow computers must be light itself. The bunny is drawn 60 times a second only for jumps and pulls, 30 for small movements, 10 while it just breathes, and not at all when the window is hidden or another app is in front. With Reduce Motion on, it stays still apart from breathing.

![Every mood and movement](docs/bunny.png)

`LapDoc --bunny-sheet file.png` draws this sheet, and `--film folder` saves every picture of the animation at the top. Both are handy after changing the drawing.

## What's next

Keeping watch on Windows and Linux too, with the bunny that visits.

## Support it

LapDoc is free, and everything in it stays free. If it helped you, you can [buy me a coffee](https://buymeacoffee.com/devadathanb) or [sponsor it on GitHub](https://github.com/sponsors/DevadathanBijunath). A star helps too.

## License

[MIT](LICENSE)
