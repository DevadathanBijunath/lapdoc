# Plan for Windows

Nothing here is built yet. These are notes for whoever builds it, and every Windows detail below should be checked on a real PC before relying on it.

## Goal

The same app as on the Mac: one button, one plain answer, the bunny under the apps that use most, and one safe thing to try. Windows 11 first.

## Rules that must not change

- Never force quit, delete a file or change a setting. Always ask first and say what will happen.
- "Nothing is wrong" and "I'm not sure" are real answers. A reading that failed is never treated as fine.
- Fully offline. No accounts, no tracking. Never ask for administrator rights.
- Plain, short sentences. No scare numbers.
- LapDoc must be light. Stop drawing when the window is hidden, minimised or behind another app.

## Suggested shape

- Put it in `windows/`. Leave the Mac app alone.
- The window: a web view (WebView2 comes with Windows 11) showing `bunny/bunny.js` on a canvas.
- The part that reads the PC and closes apps: a small native program. [Wails](https://wails.io) (Go) looks like a good fit: a small download, light tools, and it also runs on Linux. Try the smallest possible window first, and choose something else if it fights back.
- Keep the rules apart from the readings, as `Sources/Diagnosis` does, so they can be tested with made-up numbers.
- Let the page ask only for named actions, such as "check" or "ask this app to close". Never let it run commands.

## Readings

| Check | Where to look | Watch out for |
|---|---|---|
| Memory full | `GlobalMemoryStatusEx`, `GetPerformanceInfo` | High use alone is normal. Look for little memory left *and* heavy traffic to the disk. |
| Traffic to the disk | the counter `\Memory\Pages Input/sec` | It also counts ordinary file reading. Add counters by their English names, because names are translated. |
| Processor | `GetSystemTimes`, `GetProcessTimes` | Take two looks a few seconds apart. Group an app's processes together. |
| Memory of each app | private working set, as Task Manager shows it | The plain working set counts shared memory more than once. |
| Disk almost full | `GetDiskFreeSpaceEx` | |
| Battery saver | `GetSystemPowerStatus` | |
| Long time since restart | `GetTickCount64` | With Fast Startup, shutting down may not reset it. Restarting does. |
| Startup apps | the `Run` registry keys and the Startup folders | Leave out the ones switched off in Settings. |
| Windows busy with itself | search indexing, Defender, Windows Update | Suggest waiting. Never suggest turning protection off. |
| Hot and slowed down | no dependable reading without administrator rights | Say it could not be checked. |

The limits in `Sources/Diagnosis/Diagnoser.swift` were chosen for macOS. Use the same ideas, but choose the numbers again from readings on real PCs.

## Asking an app to close

- Send `WM_CLOSE` to the app's own visible windows. That is the same as pressing its X, so it can still ask to save.
- Never use `TerminateProcess` or `taskkill /F`.
- Some apps hide in the corner instead of closing. Check whether it really closed, and say so honestly if it did not.
- Never offer to close Explorer, parts of Windows, or LapDoc and its own web view.
- Apps running as administrator will not accept the request. Say so.
- After an app closes, measure again. Do not assume it helped.

## Order

1. An empty window with the bunny in it.
2. The readings, printed as text, compared with Task Manager.
3. The rules, with tests that use made-up numbers.
4. The check, the answer and the apps falling on the bunny.
5. Dragging an app off to close it. Test it with a small dummy app that refuses the first time and agrees the second. Do not test on real work.
6. Measure LapDoc's own processor and memory use, counting its web view.
7. A download, with an honest note about the warning Windows may show for unsigned apps.
