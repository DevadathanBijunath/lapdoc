// node linux/test/test.mjs : the parts that need no Linux. The rest is in on-linux.sh.
import * as P from '../src/parse.mjs'
import { createRequire } from 'node:module'
globalThis.LapDocOS = 'linux'
const require = createRequire(import.meta.url)
for (const file of ['words', 'rules', 'answer', 'examples']) require(`../../windows/app/${file}.js`)
const R = globalThis.Rules
const { GiB, MiB } = R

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

test('a process name with spaces and brackets', () => {
  const s = P.stat('42 (Web (x) y) S 7 42 42 34816 -1 4194560 1 0 0 0 300 20 0 0 20 0 5 0 9001 1 2')
  is([s.pid, s.comm, s.ppid, s.tty, s.ticks, s.start], [42, 'Web (x) y', 7, 34816, 320, 9001])
  is(P.stat('rubbish'), null)
})

test('only memory of its own counts', () =>
  is(P.status('Name:\tx\nUid:\t1000\t1000\t1000\t1000\nVmRSS:\t  900 kB\nRssAnon:\t  400 kB\n'), {
    uid: 1000,
    memory: 409600,
  }))
test('memory left', () => {
  is(P.meminfo('MemTotal:       100 kB\nMemFree: 1 kB\nMemAvailable:   40 kB\n'), {
    totalBytes: 102400,
    availableBytes: 40960,
  })
  is(P.meminfo('MemTotal: 5 kB\n'), null)
})

test('waiting for the disk is not the processor being busy', () =>
  is(
    P.cpu('cpu  10 0 10 60 20 0 0 0 5 0\ncpu0 5 0 5 30 10 0 0 0 0 0\ncpu1 5 0 5 30 10 0 0 0 0 0\nintr 1\n'),
    { idle: 80, all: 100, cores: 2 },
  ))
test('swap and waiting', () => {
  is(P.swapped('pgpgin 5\npswpin 3\npswpout 4\n'), 7)
  is(P.swapped('nothing'), null)
  is(
    P.waited(
      'some avg10=0.00 avg60=0.00 avg300=0.00 total=1234\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=99\n',
    ),
    1234,
  )
})

test('the processor has a short name', () => {
  is(P.chip('model name\t: Intel(R) Core(TM) i7-8665U CPU @ 1.90GHz\n'), 'Intel Core i7-8665U')
  is(P.chip('model name\t: AMD Ryzen 7 5800X 8-Core Processor\n'), 'AMD Ryzen 7 5800X')
  is(P.chip('BogoMIPS: 1'), null)
})

test('an app is known by the unit its desktop started it in', () => {
  const at = '0::/user.slice/user-1000.slice/user@1000.service/app.slice/'
  for (const [unit, id] of [
    ['app-gnome-firefox-4242.scope', 'firefox'],
    ['app-gnome-org.gnome.TextEditor-4242.scope', 'org.gnome.TextEditor'],
    ['app-flatpak-org.mozilla.firefox-1234567.scope', 'org.mozilla.firefox'],
    ['snap.firefox.firefox-0a1b2c3d-1111-2222-3333-444455556666.scope', 'firefox_firefox'],
    ['app-org.kde.konsole-0123456789abcdef0123456789abcdef.scope', 'org.kde.konsole'],
    ['app-firefox@0123456789abcdef0123456789abcdef.service', 'firefox'],
    ['app-gnome-google\\x2dchrome-77.scope', 'google-chrome'],
    ['app-google\\x2dchrome@0123456789abcdef.service', 'google-chrome'],
    ['dbus-:1.2-org.gnome.Nautilus@0.service', 'org.gnome.Nautilus'],
  ])
    is([unit, P.unit(at + unit).ids[0]], [unit, id])
  is(P.unit(at + 'app-org.gnome.Terminal.slice/vte-spawn-0a1b2c3d-1111-2222-3333-444455556666.scope').ids, [])
  is(P.unit('0::/').ids, [])
  is(P.unit(at + 'app-nextcloud@autostart.service').autostart, true)
})

test('scripts, pages, chores and browsers', () => {
  is(P.script(['python3', '-u', '/home/x/train.py', '--fast']), 'train.py')
  is(P.script(['node']), null)
  yes(P.isPage(['chrome', '--type=renderer']), 'page')
  yes(!P.isPage(['chrome', '--type=gpu-process']), 'gpu')
  yes(P.isPage(['firefox', '-contentproc', '-childID', '3', 'tab']), 'tab')
  is(
    [P.chore('dpkg'), P.chore('localsearch-3'), P.chore('clamd'), P.chore('firefox')],
    ['updating', 'indexing', 'scanning', null],
  )
  yes(
    P.isBrowser('/usr/lib/firefox/firefox-bin') &&
      P.isBrowser('/opt/google/chrome/chrome') &&
      !P.isBrowser('/usr/bin/gedit'),
    'browser',
  )
})

test('nothing in the Linux answers talks about Windows', () => {
  const kinds = ['indexing', 'scanning', 'updating', 'system', 'tool'].map(kind => {
    const m = R.example('healthy')
    m.cpu.busy = 0.9
    m.apps = [{ id: null, name: 'x', kind, coresUsed: 6, memoryBytes: 4 * GiB, pageProcesses: 0 }]
    return m
  })
  const notes = R.example('several')
  notes.uptimeDays = 60
  notes.startupApps = 30
  for (const m of [...R.EXAMPLES.map(e => R.example(e)), ...kinds, notes, {}]) {
    const d = R.diagnose(m)
    const t = JSON.stringify([d, R.answer(d)])
    yes(
      !/Windows|Task Manager|Start menu|Battery saver|undefined/.test(t),
      t.match(/.{0,40}(Windows|Task Manager|Start menu|Battery saver|undefined).{0,20}/)?.[0],
    )
  }
})

test('an app that cannot be asked is only pointed at', () => {
  const m = R.example('memory')
  m.apps[0].canClose = false
  const d = R.diagnose(m)
  is(d.lead.fix.action, 'advice')
  yes(d.pile.find(p => p.name === 'Firefox').fix.explanation.includes("can't ask"), 'why')
})

test('Quit is called Quit', () => {
  const m = R.example('memory')
  m.apps[0].quits = true
  yes(R.diagnose(m).lead.fix.explanation.includes('choosing Quit'), 'words')
})

test('swapping that slows nothing down is not heavy', () => {
  const busy = w =>
    change(m => {
      m.memory.availableBytes = 0.7 * GiB
      m.memory.trafficBytesPerSecond = 90 * MiB
      m.memory.waiting = w
    }).lead.weight
  is([busy(0), busy(0.1), busy(null)], [62, 80, 80])
})

test('apps standing still for memory is a problem even with some left', () => {
  const d = change(m => {
    m.memory.availableBytes = 2 * GiB
    m.memory.waiting = 0.3
    m.memory.trafficBytesPerSecond = 50 * MiB
  })
  is(d.lead.cause, 'memoryFull')
  yes(d.lead.evidence.join().includes('30%'), 'told')
})

test('heat: unknown, fine, or slowed', () => {
  yes(change(() => {}).couldNotCheck.includes('Heat'), 'unknown')
  yes(change(m => { m.slowedByHeat = false }).checkedAndFine.includes('Heat'), 'fine')
  is(change(m => { m.slowedByHeat = true }).lead.cause, 'hot')
})

// What host.mjs gets back when it asks the computer outside a Flatpak's box.
test('one long answer becomes the files it was made from', () => {
  const files = P.programFiles([
    '42 (a b) S 1 42 42 0 -1\n7 (sh) R 1 7 7 0 -1\n',
    '42/status:Uid:\t1000\t1000\t1000\t1000\n42/status:RssAnon:\t  2048 kB\n7/status:Uid:\t0\t0\t0\t0\n',
    '42/cgroup:0::/user.slice/app.slice/app-gnome-org.gnome.TextEditor-42.scope\n',
    'lrwxrwxrwx 1 me me 0 Dec 31 10:00 42/exe -> /usr/bin/my app (deleted)\nls: 7/exe: Permission denied\n',
    '42/cmdline:/usr/bin/my app\x0042/cmdline:two\nlines\x0042/cmdline:\x00',
  ].join('\x01'))
  is(P.stat(files.get('/proc/42/stat')).comm, 'a b')
  is(P.status(files.get('/proc/42/status')), { uid: 1000, memory: 2 * MiB })
  is(P.status(files.get('/proc/7/status')), { uid: 0, memory: 0 })
  is(P.unit(files.get('/proc/42/cgroup')).ids[0], 'org.gnome.TextEditor')
  is(files.get('/proc/42/exe'), '/usr/bin/my app (deleted)')
  is(files.has('/proc/7/exe'), false)
  is(files.get('/proc/42/cmdline').split('\0'), ['/usr/bin/my app', 'two\nlines', '', ''])
  is(P.programFiles('').size, 0)
})

test('the disk as df tells it', () => {
  const table = 'Filesystem 1024-blocks Used Available Capacity Mounted on\n' +
    '/dev/sda2 1000 600 400 60% /home/my pc\ncomposefs 10 10 0 100% /\n'
  is(P.disks(table, 'composefs / overlay ro,seclabel 0 0\n/dev/sda2 /home btrfs rw 0 0'), [
    { totalBytes: 1024000, freeBytes: 409600, isReadOnly: false },
    { totalBytes: 10240, freeBytes: 0, isReadOnly: true },
  ])
  is(P.disks(''), [])
})

test('the answer never suggests a force quit', () => {
  for (const e of R.EXAMPLES)
    for (const f of all(diagnoseExample(e)))
      yes(
        ['close', 'storage', 'battery', 'startup', 'taskManager', 'advice'].includes(f.fix.action),
        f.fix.action,
      )
})
console.log(`${tests} tests, ${failed} failed`)
process.exit(failed ? 1 : 0)
