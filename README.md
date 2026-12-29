# Laptop Doctor

**Why is my Mac slow?** Press one button, wait a few seconds, and get one plain answer with one safe thing to try.

![The app explaining that memory is full](docs/memory.png)

(Working name. The picture uses example readings.)

- **One answer first.** Other things it noticed are listed below, in order.
- **Honest.** "Nothing is wrong right now" and "I'm not sure" are real answers. It says how sure it is, and lists what it could not check.
- **Safe.** It never deletes files and never force quits. It can open the right settings page, or ask an app to quit normally, and it always asks you first.
- **Private.** It works offline. No account, no tracking.

You can save the answer as a picture:

![A result card saying nothing is wrong](docs/card-healthy.png)

## Run it

You need macOS 14 or later and Apple's free Command Line Tools (`xcode-select --install`). Xcode is not needed.

```sh
./scripts/build-app.sh
open "build/Laptop Doctor.app"
```

The same answer in a terminal:

```sh
"build/Laptop Doctor.app/Contents/MacOS/LaptopDoctor" --print
```

Add `--json` to see the raw readings, or `--card result.png` to save the picture. Add `--example memory` (or `healthy`, `disk`, `busy`, `unsure`) to use made-up readings.

## Test it

```sh
./scripts/test.sh
```

## What it checks

| Check | Where the number comes from |
|---|---|
| Memory full | macOS memory pressure, and how much is moving to and from swap right now |
| One app using the processor, or too many things at once | processor time used by each process during the check |
| Browser with a lot open | number of page processes, and their memory |
| Disk almost full | free space, as Finder counts it |
| Hot and slowed down | the heat level macOS reports |
| Low Power Mode | the macOS setting |
| Sorting files or photos | processor time used by Spotlight and photo analysis |
| Long time since restart | time since the Mac started |
| Many startup helpers | launch files installed by other apps |
| Small or older Mac | only mentioned when it is the limit right now, never as the main answer |

## What it cannot tell you

- It only sees the seconds it watches. If the Mac is slow now and then, run it while it is slow.
- It cannot see a slow internet connection or a failing disk.
- It cannot read the Login Items list, so it may count too few startup helpers.
- Safari's page processes belong to macOS, not to Safari, so Safari's memory is undercounted.
- The limits it uses are judgement calls. They are all in `Sources/Diagnosis/Diagnoser.swift`.

## How it is built

- `Sources/Diagnosis`: the rules. No system calls, so tests can use made-up readings.
- `Sources/SystemReader`: reads the Mac. Changes nothing.
- `Sources/LaptopDoctor`: the window, the result card and `--print`.
- `Resources/pet`: the character, one SVG per state. Replace the files to swap the character.
