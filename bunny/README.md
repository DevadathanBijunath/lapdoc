# The bunny

The original bunny, in plain JavaScript with no dependencies. `bunny.js` is the source of truth for its shape, springs, moods and movements. The Mac app is a port of it.

![Every mood and movement](../docs/bunny.png)

- Use the look called `print`.
- `node test.js` checks that every mood stays stable and every movement ends.
- `node golden.js` remakes `Tests/DiagnosisTests/golden.json`, the exact poses that ports are checked against.

| Mood | Name in code | When |
|---|---|---|
| Healthy | `healthy` | nothing is wrong |
| Tired | `tired` | a small problem |
| Sick | `sick` | a real problem |
| Very sick | `verySick` | a serious problem |
| Sleeping | `sleeping` | not checked yet |

The further the ears fall, the worse it feels. Never show it dead: it can always get better. It is white, so keep it off white backgrounds. With reduced motion on, use `calm: true`.

The apps piled on top are not in this file. That part is in `Sources/BunnyMotion/Pile.swift` and `Sources/LapDoc/PileDrawing.swift`.
