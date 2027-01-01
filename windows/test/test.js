// node windows/test/test.js : the rules, the answer and the pile. The page itself is not tested here.
'use strict'
require('../../bunny/bunny.js')
require('../app/pile.js')
for (const file of ['words', 'rules', 'answer', 'examples']) require(`../app/${file}.js`)
const R = globalThis.Rules
const { GiB, MiB } = R
const golden = require('../../Tests/DiagnosisTests/golden.json')

let tests = 0
let failed = 0
function test(name, run) {
  tests++
  try {
    run()
    console.log('ok  ' + name)
  } catch (error) {
    failed++
    console.log('FAILED  ' + name + '\n      ' + error.message)
  }
}
// is(what came out, what it should be)
function is(got, wanted, why = '') {
  const [a, b] = [JSON.stringify(got), JSON.stringify(wanted)]
  if (a !== b) throw Error(`${why} got ${a}, wanted ${b}`)
}
function yes(value, why) {
  if (!value) throw Error(why)
}

// The diagnosis of a healthy PC after `f` has changed its readings.
function change(f) {
  const readings = R.example('healthy')
  f(readings)
  return R.diagnose(readings)
}
const diagnoseExample = (name, closed) => R.diagnose(R.example(name, closed))
const all = d => [d.lead, ...d.others].filter(Boolean)
const cause = (d, c) => all(d).find(f => f.cause === c)
const app = o => ({ id: 'a', name: 'A', kind: 'app', coresUsed: 0, memoryBytes: 0, pageProcesses: 0, ...o })

test('a quiet PC is healthy', () => {
  const d = change(() => {})
  is(d.verdict, 'healthy')
  is(d.lead, null)
  is(d.mood, 'healthy')
})

test('memory in use alone is not a problem', () => {
  const d = change(m => { m.memory.availableBytes = 1.2 * GiB })
  is(d.verdict, 'healthy')
})

test('reading big files with memory to spare is not a problem', () => {
  const d = change(m => { m.memory.trafficBytesPerSecond = 300 * MiB })
  is(d.verdict, 'healthy')
})

test('full memory with heavy traffic is sure, and leads', () => {
  const d = diagnoseExample('memory')
  is(d.lead.cause, 'memoryFull')
  is(d.lead.confidence, 'sure')
  is(d.mood, 'verySick')
  is(d.lead.fix, { ...d.lead.fix, action: 'close', id: 'example.browser' })
})

test('little memory left without traffic is only a maybe', () => {
  const d = change(m => {
    m.memory.availableBytes = 0.7 * GiB
    m.memory.trafficBytesPerSecond = 0
  })
  is(d.lead.confidence, 'maybe')
  is(d.lead.title, 'Memory may be running short')
  is(d.mood, 'tired')
})

test('a hidden program is named instead of the wrong app', () => {
  const d = change(m => {
    m.memory.availableBytes = 0.2 * GiB
    m.apps.push(app({ id: null, name: 'worker', kind: 'tool', memoryBytes: 4 * GiB }))
  })
  yes(d.lead.evidence.join().includes('worker'), 'not named')
  is(d.lead.fix.action, 'taskManager')
})

test('one busy app is found', () => {
  const d = diagnoseExample('busy')
  is(d.lead.cause, 'busyApp')
  is(d.pile[0].isBusy, true)
  is(d.pile[0].amount, '64% of processor')
})

test('one busy core on a big processor is only a note', () => {
  const d = change(m => { m.apps = [app({ coresUsed: 1 })] })
  is(d.verdict, 'healthy')
  is(d.others[0].weight, 25)
})

test('a busy processor with no single app', () => {
  const d = change(m => {
    m.cpu.busy = 0.95
    m.apps = Array.from({ length: 12 }, (_, i) => app({ id: 'a' + i, coresUsed: 0.6 }))
  })
  is(d.lead.cause, 'busyOverall')
})

test('virus checks, updates and indexing are explained once and never blamed on an app', () => {
  for (const kind of ['scanning', 'updating', 'indexing']) {
    const d = change(m => {
      m.cpu.busy = 0.9
      m.apps = [app({ id: null, kind, name: 'x', coresUsed: 6 })]
    })
    is(d.lead.cause, kind)
    is(all(d).length, 1)
    is(d.lead.fix.action, 'advice')
    is(d.pile, [])
  }
})

test('nobody is told to switch protection off', () => {
  const d = change(m => { m.apps = [app({ id: null, kind: 'scanning', coresUsed: 6 })] })
  yes(!/turn|switch|disable/i.test(JSON.stringify(d.lead)), 'it says so')
})

test('disk limits', () => {
  is(change(m => { m.disk.freeBytes = GiB }).lead.weight, 85)
  is(change(m => { m.disk.freeBytes = 4 * GiB }).lead.weight, 68)
  is(change(m => { m.disk.freeBytes = 12 * GiB }).lead.weight, 45)
  const smallDisk = change(m => { m.disk = { totalBytes: 64 * GiB, freeBytes: 12 * GiB } })
  is(cause(smallDisk, 'diskFull'), undefined)
})

test('a small PC is only mentioned when memory is the trouble', () => {
  yes(cause(diagnoseExample('memory'), 'smallMemory'), 'missing')
  is(cause(diagnoseExample('healthy'), 'smallMemory'), undefined)
})

test('small notes never lead', () => {
  const d = change(m => {
    m.uptimeDays = 90
    m.startupApps = 40
  })
  is(d.verdict, 'healthy')
  is(d.others.length, 2)
})

test('missing readings are never called fine', () => {
  const d = R.diagnose({})
  is(d.verdict, 'unsure')
  is(d.checkedAndFine, [])
  is(d.pile, [])
  const everything = [
    'Memory', 'Processor', 'Open apps', 'Disk space',
    'Heat', 'Power mode', 'Last restart', 'Startup apps',
  ]
  for (const part of everything) yes(d.couldNotCheck.includes(part), part)
})

test('no processor reading means not sure', () =>
  is(change(m => { m.cpu = null }).verdict, 'unsure'))

test('heat is always listed as not checked', () =>
  yes(change(() => {}).couldNotCheck.includes('Heat'), 'missing'))

test('the pile holds five at most, biggest first, without parts of Windows', () => {
  const d = change(m => {
    m.apps = [
      app({ id: null, kind: 'system', memoryBytes: 3 * GiB }),
      ...Array.from({ length: 9 }, (_, i) => app({ id: 'a' + i, memoryBytes: (0.3 + i * 0.1) * GiB })),
    ]
    m.disk.freeBytes = GiB
  })
  is(d.pile.length, 5)
  is(d.pile[0].id, 'disk')
  is(d.pile[1].id, 'a8')
  yes(d.pile.slice(2).every((p, i) => p.share <= d.pile[i + 1].share), 'order')
})

test('only things with an id can be closed, and force quit is never suggested', () => {
  const allowed = ['close', 'storage', 'battery', 'startup', 'taskManager', 'advice']
  for (const name of R.EXAMPLES) {
    for (const { fix } of all(diagnoseExample(name))) {
      yes(allowed.includes(fix.action), fix.action)
      if (fix.action === 'close') yes(fix.id && fix.explanation.includes('asks'), 'explain')
      if (fix.action !== 'advice') yes(fix.explanation, 'no explanation')
    }
  }
})

test('closing the example browser really helps the example', () => {
  const d = diagnoseExample('memory', ['example.browser'])
  is(d.verdict, 'healthy')
})

test('same readings, same answer', () => is(diagnoseExample('memory'), diagnoseExample('memory')))

// ---- one problem first
const edge = o =>
  app({
    id: 'e',
    name: 'Edge',
    kind: 'browser',
    coresUsed: 2.6,
    memoryBytes: 3.4 * GiB,
    pageProcesses: 52,
    ...o,
  })
const full = { totalBytes: 8 * GiB, availableBytes: 0.3 * GiB, trafficBytesPerSecond: 48 * MiB }
const answered = f => R.answer(change(f))
const text = a => [
  a.headline,
  a.reason,
  a.doubt,
  a.fix && a.fix.title,
  a.details.sureness,
  ...a.details.why,
  ...a.details.fine,
  ...a.details.missing,
  ...[...a.more, ...a.details.tips].flatMap(t => [t.title, ...t.reasons, ...t.fixes.map(f => f.title)]),
]
test('one app is never listed twice', () => {
  const d = diagnoseExample('several')
  const a = R.answer(d)
  is(d.others.filter(f => f.app && f.app.name === 'Edge').length, 2)
  is(a.headline, 'Memory is full')
  is(a.fix.title, 'Close Edge')
  is(a.reason, 'Edge is using about 3.4 GB of memory and 33% of the processor, and has a lot open.')
  is(a.more.map(t => t.id), ['batterySaver', 'diskFull'])
  yes(![...a.more, ...a.details.tips].some(t => t.title.includes('Edge')), 'listed again')
})

test("another app's problems share one entry", () => {
  const a = answered(m => {
    m.memory = full
    m.cpu.busy = 0.71
    m.apps = [app({ id: 'p', name: 'Photos', memoryBytes: 4 * GiB }), edge()]
  })
  is(a.reason, 'Photos is using about 4 GB of memory.')
  is(a.more.map(t => t.title), ['Edge: 2 things'])
  is(a.more[0].fixes.map(f => f.title), ['Close Edge', "Close tabs you don't need in Edge."])
})

test('nothing is lost', () => {
  for (const m of [...R.EXAMPLES.map(e => R.example(e)), {}, { ...R.example('disk'), memory: null }]) {
    const d = R.diagnose(m)
    const a = R.answer(d)
    const t = text(a)
    for (const f of all(d)) {
      yes(f.evidence.every(s => t.includes(s)), f.cause)
      yes(t.includes(f.fix.title) || (f.app && f.app.id === d.lead.app.id), f.fix.title)
    }
    yes([...d.checkedAndFine, ...d.couldNotCheck].every(s => t.includes(s)), 'checks')
    if (!d.lead) is([a.reason, ...a.details.why].join(' '), d.detail)
  }
})

test('small things wait in Details', () => {
  is(
    R.answer(diagnoseExample('several')).details.tips.map(t => t.id),
    ['smallMemory', 'longUptime', 'startupApps'],
  )
  is(answered(m => { m.uptimeDays = 40 }).more, [])
})

test('doubt needs no click', () => {
  is(R.answer(diagnoseExample('several')).doubt, null)
  is(
    answered(m => { m.memory.availableBytes = 0.7 * GiB }).doubt,
    "This could be the reason, but I'm not certain.",
  )
  is(
    answered(m => {
      m.memory = null
      m.disk.freeBytes = GiB
    }).doubt,
    "I couldn't check everything, so there may be another reason.",
  )
  is(answered(() => {}).doubt, "I can't check for heat on Windows.")
  is(answered(m => { m.disk = null }).doubt, "I couldn't check everything.")
  const u = R.answer(diagnoseExample('unsure'))
  is(
    [u.headline, u.reason, u.fix],
    ["I'm not sure", "I couldn't read enough to give you an honest answer.", null],
  )
})

test('the reason is short and adds to the headline', () => {
  is(R.answer(diagnoseExample('busy')).reason, 'It is using about 64% of the processor.')
  is(
    answered(m => {
      m.memory = full
      m.apps = []
    }).reason,
    'This PC has 8 GB of memory, and only 0.3 GB is free for new things.',
  )
  is(
    answered(m => {
      m.memory = full
      m.apps = [app({ id: null, name: 'worker', kind: 'tool', memoryBytes: 4 * GiB })]
    }).reason,
    'A program called worker is using about 4 GB of memory.',
  )
  const a = answered(m => {
    m.memory.availableBytes = 0.7 * GiB
    m.apps = [
      edge({ coresUsed: 0, memoryBytes: 2.7 * GiB }),
      app({ id: 'p', name: 'Photos', memoryBytes: 3 * GiB }),
    ]
  })
  is(
    [a.headline, a.reason],
    [
      'Edge has a lot open',
      'It is running 52 page processes for tabs and extensions, using about 2.7 GB of memory.',
    ],
  )
})

test('closing the browser clears its problems in the example', () => {
  const a = R.answer(diagnoseExample('several', ['example.browser']))
  yes(!text(a).join().includes('Edge'), 'still there')
})

test('with nothing on its head it moves exactly like the original bunny', () => {
  const films = new Map()      // the poses of each movement, made by bunny/golden.js
  for (const pose of golden.poses) {
    const name = pose.action + '|' + pose.mood
    films.set(name, [...(films.get(name) || []), pose])
  }
  let worst = 0
  const compare = (got, wanted) => { worst = Math.max(worst, Math.abs(got - wanted)) }
  for (const poses of films.values()) {
    const { action, mood } = poses[0]
    const bunny = new LoadedBunny({ mood, rand: () => 0.6 })
    const pile = new Pile()
    bunny.nextIdle = bunny.blinkAt = 99
    if (action === 'pull') bunny.pull(90, -130)
    else if (action) bunny.play(action)
    for (let i = 1; i <= 60; i++) {
      bunny.step(1 / 60)
      pile.step(1 / 60, bunny)
      if (action === 'pull' && i === 30) bunny.letGo()
      const pose = poses.find(p => Math.abs(p.t - i / 60) < 1e-6)
      if (!pose) continue
      for (const name in pose.springs) compare(bunny.s[name].v, pose.springs[name])
      pose.earL.forEach((angle, j) => compare(bunny.ears[0].a[j], angle))
    }
  }
  yes(worst < 1e-3, 'furthest ' + worst)
})

function move(bunny, pile, seconds) {
  for (let i = 0; i < seconds * 60; i++) {
    bunny.step(1 / 60)
    pile.step(1 / 60, bunny)
  }
}
// The bunny and its pile, a few seconds after everything has landed.
function settle(d, seconds = 6) {
  const bunny = new LoadedBunny({ mood: d.mood, rand: () => 0.6 })
  const pile = new Pile()
  pile.drop(d.pile.map(load => ({ ...load, half: Pile.sizeOf(load, false) })), 0.3)
  for (let i = 0; i < seconds * 60; i++) {
    bunny.stayStill()
    bunny.step(1 / 60)
    pile.step(1 / 60, bunny)
  }
  return [bunny, pile]
}
test('the tower stands, in order, and squashes the bunny', () => {
  const [bunny, pile] = settle(diagnoseExample('memory'))
  is(pile.items.length, 5)
  yes(pile.items.every(i => i.landed), 'landed')
  yes(pile.items.every((i, n) => !n || i.y < pile.items[n - 1].y), 'order')
  yes(pile.speed < 14, 'speed ' + pile.speed)
  yes(bunny.sink > 0.5, 'sink ' + bunny.sink)
  is(bunny.picturesPerSecond, 10)
})

test('a small tug puts it back, a real pull asks first', () => {
  const [bunny, pile] = settle(diagnoseExample('memory'))
  const id = pile.items[0].id
  pile.hold(id, 60, -300)
  is(pile.release(id), false)
  pile.hold(id, 330, -400)
  is(pile.release(id), true)
  is(pile.get(id).phase, 'aside')
  pile.putBack(id)
  move(bunny, pile, 4)
  is(pile.items.length, 5)
  yes(pile.get(id).landed, 'landed')
})

test('without its load it springs back up', () => {
  const [bunny, pile] = settle(diagnoseExample('memory'))
  pile.items.map(i => i.id).forEach(id => pile.remove(id))
  move(bunny, pile, 4)
  is(pile.items.length, 0)
  yes(Math.abs(bunny.sink) < 0.01, 'sink')
})

test('a long, rough minute never breaks it', () => {
  const [bunny, pile] = settle(diagnoseExample('memory'))
  for (let i = 0; i < 3600; i++) {
    if (i % 90 === 0) bunny.pull(190, -190)
    if (i % 90 === 30) bunny.letGo()
    if (i % 200 === 0) bunny.poke()
    bunny.step(1 / 60)
    pile.step(1 / 60, bunny)
    for (const { x, y, angle } of pile.items) {
      yes([x, y, angle].every(isFinite) && Math.abs(x) < 480, 'at ' + x)
    }
  }
})

console.log(`${tests} tests, ${failed} failed`)
process.exit(failed ? 1 : 0)
