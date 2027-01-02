# The Windows version

The same idea as on the Mac: one button, one plain answer, the bunny under the apps that use most, and one safe thing to try.

## What it can and can't do

- It never deletes a file or changes a setting. It can ask an app to close, the same as pressing its X, or open a Settings page or Task Manager. It asks you first.
- When you close an app, you choose between asking it to close normally and force quit. Force quit stops it at once, and LapDoc warns you that unsaved work will be lost.
- An app can say no, or ask you to save. Then it goes back on the bunny.
- "Nothing is wrong right now" and "I'm not sure" are real answers. A reading that failed is never treated as fine.
- It makes no network requests of its own. The one web link, "Buy me a coffee" at the bottom of Details, opens in your browser, and only if you click it. It needs no administrator rights. Its window is drawn by Microsoft's WebView2, which comes with Windows 11 and keeps its working files in `%LOCALAPPDATA%\LapDoc`. To remove LapDoc, delete that folder and the app's folder.

## Build and test

```powershell
powershell -ExecutionPolicy Bypass -File windows\build.ps1
windows\build\LapDoc\LapDoc.exe
```

The first build downloads Microsoft's WebView2 package (about 10 MB) and checks that it is the expected file. The compiler is the one that comes with Windows.

The rules and the pile have tests that need [Node](https://nodejs.org): `node windows/test/test.js`.

- `LapDoc.exe --example memory` (or `healthy`, `disk`, `busy`, `unsure`, `several`) uses made-up readings.
- `LapDoc.exe --readings file.json` writes one set of real readings and stops. It lists the programs you have running, so look through it before sharing it.
- `windows/test/dummy` is a small app that holds memory and refuses to close the first time, for testing that part without risking real work.

## How it is built

- [How LapDoc works](how-it-works.md) follows one check through all the files.
- `windows/app`: the page. `main.js` runs a check, `rules.js` turns readings into an answer, `page.js` shows the words, `pile.js` is the physics and `draw.js` the drawing. The bunny is `bunny/bunny.js`.
- `windows/src`: a small C# program that owns the window, reads the PC and asks apps to close. The page can only ask it for a few named things, and can only close an app that was in the last check.

## Where the numbers come from

| Check | Source | Good to know |
|---|---|---|
| Memory full | `GlobalMemoryStatusEx`, and Windows' own low memory signal | High use alone is normal. It looks for little memory left *and* heavy traffic to the disk. |
| Traffic to the disk | the counter `\Memory\Pages/sec` | It also counts ordinary file reading, so it is only used when memory is short. |
| Processor | `GetSystemTimes`, and the time used by each process | An app and its helpers are counted together. |
| Memory of each app | private working set | The same figure as in Task Manager. |
| Disk almost full | `GetDiskFreeSpaceEx` | |
| Battery saver | `GetSystemPowerStatus` | |
| Long time since restart | `GetTickCount64` | With Fast Startup, shutting down may not reset it. Restarting does. |
| Startup apps | the `Run` registry keys and Startup folders | Leaves out the ones switched off. Misses Store apps. |
| Windows busy with itself | search indexing, Defender, Windows Update | It suggests waiting, never turning protection off. |
| Hot and slowed down | | Not checked: there is no dependable reading without administrator rights. |

The limits are judgement calls. They are all in `windows/app/rules.js`.

## What it costs to run

Measured on an Intel Core i7-8665U laptop from 2019 that was fully busy with other work, as a share of one of its eight logical processors:

| | Share of one processor |
|---|---|
| Bunny asleep, waiting | about 20% |
| Very sick, five things on its head | about 40% |
| Dragging, or jumping again and again | up to 90% |
| Another app in front, or minimised | about 0 to 1% |

It uses about 160 to 300 MB of memory, nearly all of it for WebView2.
