# How LapDoc works

A short tour of the code. It follows one check, from pressing the button to the answer, and then shows how to add a check of your own.

## The idea

Every version of LapDoc does the same four things:

1. **Read.** Watch the computer for a few seconds and write down numbers.
2. **Decide.** Give those numbers to the rules. The rules find what is wrong and which thing matters most.
3. **Show.** Put the answer in plain words, and the biggest apps on the bunny's head.
4. **Ask.** If you say yes, ask an app to close. Then check again.

Step 2 never touches the computer. It only gets numbers and gives back an answer, so the same numbers always give the same answer. That is why the tests can use made-up readings.

|  | Mac | Windows | Linux |
| --- | --- | --- | --- |
| Language | Swift | C# and JavaScript | JavaScript |
| Read | `Sources/SystemReader` | `windows/src` | `linux/src` |
| Decide | `Sources/Diagnosis` | `windows/app/rules.js` | the same file |
| Show | `Sources/LapDoc` | the page in `windows/app` | the same page |
| Bunny | `Sources/BunnyMotion` | `bunny/bunny.js` | the same file |

## One check on Windows and Linux

Start here if you know a little JavaScript. Read the files in this order.

1. **[windows/app/main.js](../windows/app/main.js)**. The button calls `check()`. It wakes the bunny and sends the message `{ do: 'check' }` to the program around the page.
2. **The reader.** A web page can't look at the computer, so a small program around it does.
   - Windows: [MainWindow.cs](../windows/src/MainWindow.cs) hears the message, and `Measure` in [Reader.cs](../windows/src/Reader.cs) takes the readings. [AppFinder.cs](../windows/src/AppFinder.cs) puts each app together with its helpers.
   - Linux: [window.mjs](../linux/src/window.mjs) hears it, and [reader.mjs](../linux/src/reader.mjs) takes the readings. In the Flatpak, [host.mjs](../linux/src/host.mjs) fetches them from outside its box.
3. **Back in main.js.** While it watches, small `beat` messages arrive and `heardBeat()` draws them as graphs. At the end one `readings` message arrives, and `finish()` takes over.
4. **[windows/app/rules.js](../windows/app/rules.js)**. This is the heart of LapDoc. `diagnose()` is near the end of the file. It asks one small function about each part: memory, processor, disk and so on. Each gives back a *finding*, or `null` when that part is fine.
5. **[windows/app/answer.js](../windows/app/answer.js)**. Puts the findings in the order a person should meet them: one problem first, then what else, then the details.
6. **[windows/app/page.js](../windows/app/page.js)** puts the words on the screen. **[pile.js](../windows/app/pile.js)** drops the apps onto the bunny, and **[draw.js](../windows/app/draw.js)** draws it all.
7. **Closing an app.** The page asks you first. Then [Closer.cs](../windows/src/Closer.cs) or [reader.mjs](../linux/src/reader.mjs) asks the app to close, the same as pressing its X. When it has closed, `check()` runs again.

The words that differ between Windows and Linux are in [words.js](../windows/app/words.js).

## One check on the Mac

The same steps in Swift.

1. **[MainView.swift](../Sources/LapDoc/MainView.swift)** is the window. Its button calls `check()` in **[Model.swift](../Sources/LapDoc/Model.swift)**.
2. **[SystemReader.swift](../Sources/SystemReader/SystemReader.swift)** watches the Mac. The list of apps comes from [Processes.swift](../Sources/SystemReader/Processes.swift). Everything it learns goes into one `Measurements`, described in [Measurements.swift](../Sources/Diagnosis/Measurements.swift).
3. **[Diagnoser.swift](../Sources/Diagnosis/Diagnoser.swift)** decides. `diagnose()` goes through the rules, and the rules are in [Rules.swift](../Sources/Diagnosis/Rules.swift).
4. **[Answer.swift](../Sources/Diagnosis/Answer.swift)** puts the findings in order.
5. **[ResultView.swift](../Sources/LapDoc/ResultView.swift)** shows the words. **[BunnyStage.swift](../Sources/LapDoc/BunnyStage.swift)** shows the bunny with the apps on its head.
6. **[Quitter.swift](../Sources/LapDoc/Quitter.swift)** asks an app to quit, after you said yes.

The bunny that visits your screen starts in [Watching.swift](../Sources/LapDoc/Watching.swift) and [DesktopBunny.swift](../Sources/LapDoc/DesktopBunny.swift).

## How the rules choose

A finding has a **weight** from 0 to 100. It says how much this thing matters.

- The heaviest finding becomes the answer.
- Below 40, a finding is only a tip in the details. It never makes the bunny sick.
- The bunny is tired from 40, sick from 60 and very sick from 85.

A finding also has a **confidence**: `maybe`, `likely` or `sure`. It decides whether LapDoc says "this could be the reason" or "I'm sure".

Two rules are about honesty:

- A number that could not be read is `null` (`nil` in Swift). It means "I couldn't check", never "this is fine".
- Lots of memory in use is normal. LapDoc only calls it a problem when something else shows trouble too, such as hardly any memory left.

## Add your own check

Let's add a tip: "You have a lot of apps open", when 15 or more apps have a window. The readings already have the list of apps, so only the rules need to change.

### In JavaScript, for Windows and Linux

Open [windows/app/rules.js](../windows/app/rules.js). Next to the other rules, such as `startupFinding`, add:

```js
const MANY_APPS = 15

function manyAppsFinding(m) {
  // Only apps with a window have an id. Hidden programs don't.
  const open = (m.apps || []).filter(app => app.id)
  if (open.length < MANY_APPS) return null
  return {
    cause: 'manyApps', title: 'You have a lot of apps open',
    evidence: [`${open.length} apps have a window open.`],
    confidence: 'maybe', weight: 20,
    fix: advice("Close the ones you don't need."),
  }
}
```

The weight is 20, so it is a tip and never the main answer.

Then call it in `diagnose()`, just before `found.sort(byImportance)`:

```js
  const manyApps = manyAppsFinding(m)
  if (manyApps) found.push(manyApps)
```

Now add a test, so nobody breaks it by accident. Put it in [windows/test/test.js](../windows/test/test.js), after the other rules:

```js
test('many open apps are only a tip', () => {
  const open = count => Array.from({ length: count }, (_, i) => app({ id: 'app' + i, name: 'App ' + i }))
  const d = change(m => { m.apps = open(15) })
  is(d.verdict, 'healthy')
  yes(cause(d, 'manyApps'), 'no tip')
  is(cause(change(m => { m.apps = open(14) }), 'manyApps'), undefined)
})
```

`change` starts with a healthy PC and changes one thing. Run the tests:

```sh
node windows/test/test.js
```

### In Swift, for the Mac

1. In [Finding.swift](../Sources/Diagnosis/Finding.swift), add `manyApps` to the list in `Cause`.
2. In [Rules.swift](../Sources/Diagnosis/Rules.swift), after `startupFinding`, add:

   ```swift
   static func manyAppsFinding(_ m: Measurements) -> Finding? {
       let open = (m.apps ?? []).filter { $0.bundleID != nil }
       guard open.count >= 15 else { return nil }
       return Finding(
           cause: .manyApps, title: "You have a lot of apps open",
           evidence: ["\(open.count) apps are open."],
           confidence: .maybe, weight: 20,
           fix: Fix(.advice, "Close the ones you don't need.", ""))
   }
   ```

3. In [Diagnoser.swift](../Sources/Diagnosis/Diagnoser.swift), next to `notes.add(startupFinding(m))`, add `notes.add(manyAppsFinding(m))`.
4. In [DiagnoserTests.swift](../Tests/DiagnosisTests/DiagnoserTests.swift), add this test, and its name to the list called `all` at the end:

   ```swift
   static func manyOpenAppsAreOnlyATip() {
       func open(_ count: Int) -> Diagnosis {
           diagnose { $0.apps = (1...count).map { .init(name: "App \($0)", bundleID: "app.\($0)") } }
       }
       expect(open(15).verdict == .healthy)
       expect(open(15).others.contains { $0.cause == .manyApps })
       expect(!open(14).others.contains { $0.cause == .manyApps })
   }
   ```

5. Run `./scripts/test.sh`.

### If your check needs a new number

Read it in the reader first: `Measure` in Reader.cs, `measure` in reader.mjs and SystemReader.swift. Give back `null` when it can't be read. Add a normal value to the healthy example in [examples.js](../windows/app/examples.js) and [Example.swift](../Sources/LapDoc/Example.swift), and to `healthy()` at the top of DiagnoserTests.swift. Then write the rule as above.

### Before you call it done

- Would it be true on every computer? If you are not sure, use `maybe` and a small weight.
- Does it say what the person can do?
- Would a parent understand the words?
