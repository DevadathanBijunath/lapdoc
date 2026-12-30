// Turns readings into an answer. Pure: same readings in, same answer out.
// The same ideas as Sources/Diagnosis on the Mac, with limits chosen again for Windows and Linux.
// The limits are judgement calls, kept in one place so they can be argued about.
(function (root) {
'use strict'
const MiB = 1048576, GiB = 1073741824
const LIMIT = {
  problem: 40,                                      // below this a finding is only a side note
  memoryTight: 0.10, memoryFull: 0.05,              // share of memory still available
  promisedHigh: 0.92,                               // memory promised to apps, out of memory and page file together
  trafficHeavy: 20 * MiB, trafficSome: 4 * MiB,     // bytes a second between memory and disk
  waitingLong: 0.20,                                // share of the time that apps stood still for lack of memory (Linux tells)
  diskTiny: 5 * GiB, diskLow: 15 * GiB,
  cpuHigh: 0.85, cpuBusy: 0.60,
}

// The words that differ. The window says which system it is on by setting LapDocOS before this file loads.
const WORDS = {
  windows: {
    traffic: 'memory and the disk, which is much slower', noTraffic: "It isn't using the disk to make up for it yet, so I'm less certain.",
    promised: (a, b) => `Windows has promised ${a} to what's open, out of the ${b} it can give.`,
    listTitle: 'Look at it in Task Manager', list: 'Opens Task Manager, which lists everything that is running. Nothing is closed for you.',
    listOne: name => `${name} has no window, so I can't ask it to close. This opens Task Manager, where it is listed. Nothing is closed for you.`,
    indexing: 'Windows is sorting your files for search', scanning: 'Windows is checking your files for viruses', updating: ['Windows is updating itself', 'It stops by itself when it is done. It may ask you to restart.'],
    systemBusy: 'Windows is busy with its own work', systemPart: name => `A part of Windows called ${name}`, ownWork: "Windows' own work",
    diskTrouble: 'Windows uses that space when memory runs short, so the two can add up.', disk: 'Windows needs free space to work, and updates may fail.',
    storageTitle: 'Open Storage settings', storage: 'Opens Settings at Storage, which shows what takes up space. You decide what to remove.',
    saver: 'Battery saver is on', saverWhy: 'Windows holds apps back in this mode to save battery.', saverFix: 'Opens Settings at Power and battery. You can turn Battery saver off there. The battery will run down faster.',
    restart: ["Shutting down often doesn't count, because Windows saves its state to start faster. Restarting does."], restartFix: 'Save your work, then choose Restart from the Start menu.',
    startup: n => `I found ${n} apps set to start with Windows.`, startupFix: 'Opens Settings at Startup apps. You choose what stays on. Nothing is changed for you.',
    moving: 'Moving between memory and disk', background: 'You may find it near the clock.', refused: name => `Windows didn't let me ask ${name}. Try closing it yourself.`,
    noHeat: "I can't check for heat on Windows.", example: { browser: 'Edge', music: 'Media Player', notes: 'Notepad' },
  },
  linux: {
    traffic: 'memory and swap space, which is slower', noTraffic: "It isn't leaning on swap space yet, so I'm less certain.",
    promised: (a, b) => `${a} has been promised to what's open, out of ${b}.`,
    listTitle: 'Look at it in the system monitor', list: 'Opens your system monitor, which lists everything that is running. Nothing is closed for you.',
    listOne: name => `I can't ask ${name} to close. This opens your system monitor, where it is listed. Nothing is closed for you.`,
    indexing: 'Your files are being sorted for search', scanning: 'Your files are being checked for viruses', updating: ['Updates are being installed', 'It stops by itself when it is done.'],
    systemBusy: 'A background service is busy', systemPart: name => `A service called ${name}`, ownWork: 'Updates and file indexing',
    diskTrouble: 'A full disk makes everything harder when memory is short too.', disk: 'The system needs free space to work, and updates may fail.',
    storageTitle: 'See what takes up space', storage: 'Opens your disk usage app, which shows what takes up space. You decide what to remove.',
    saver: 'Power saver is on', saverWhy: 'The processor is held back in this mode to save battery.', saverFix: 'Opens Settings at Power. You can choose another power mode there. The battery will run down faster.',
    restart: [], restartFix: 'Save your work, then restart it.',
    startup: n => `I found ${n} apps set to start when you sign in.`, startupFix: 'Opens your startup apps. You choose what stays on. Nothing is changed for you.',
    moving: 'Moving between memory and swap', background: '', refused: name => `${name} couldn't be asked. Try closing it yourself.`,
    noHeat: "I couldn't check for heat on this PC.", example: { browser: 'Firefox', music: 'Rhythmbox', notes: 'Text Editor' },
  },
}
const W = WORDS[root.LapDocOS] || WORDS.windows

const trim = v => { const r = Math.round(v * 10) / 10; return r >= 20 || r === Math.round(r) ? String(Math.round(r)) : r.toFixed(1) }
const gb = b => trim(b / GiB) + ' GB'               // the way Windows and most Linux system monitors count memory
const mb = b => Math.round(b / MiB) + ' MB'
const percent = f => Math.round(f * 100) + '%'
const SURE = { maybe: 0, likely: 1, sure: 2 }
const has = v => v !== null && v !== undefined

const fix = (action, title, explanation = '', id) => ({ action, title, explanation, id })
const taskManager = title => fix('taskManager', title, W.list)
// On Linux some apps can't be asked from outside, and the readings say which.
const close = a => a.canClose === false ? fix('advice', `Close ${a.name} yourself if you don't need it.`, `I can't ask ${a.name} to close on this system. Save your work, then close it with its own X.`, a.id) : fix('close', 'Close ' + a.name,
  `This asks ${a.name} to close, the same as ${a.quits ? 'choosing Quit in its menu' : 'pressing its X'}. It may ask you to save first. If you still need ${a.name}, close some of its windows or tabs instead.`, a.id)

// The app a finding is about, so its problems can be shown together. `uses` is what it takes, in a few words.
const about = (a, uses) => ({ id: a.id || 'program:' + a.name, name: a.name, who: a.id ? a.name : 'A program called ' + a.name, uses })

function impact(f) {
  if (f.confidence === 'sure') return 'Slowing it down'
  if (f.confidence === 'likely') return 'Probably slowing it'
  return f.weight >= LIMIT.problem ? 'Might be slowing it' : 'Just a note'
}

function memoryFinding(m) {
  const mem = m.memory
  if (!mem) return null
  const left = mem.availableBytes / mem.totalBytes, rate = mem.trafficBytesPerSecond || 0
  const promised = mem.commitLimitBytes ? mem.commitBytes / mem.commitLimitBytes : 0
  const full = left < LIMIT.memoryFull || mem.low === true || mem.waiting >= LIMIT.waitingLong, tight = left < LIMIT.memoryTight, crowded = promised >= LIMIT.promisedHigh
  // Lots of memory in use is normal, and so is reading files from the disk. Only the two together are trouble.
  // Linux also says how long apps stood still for memory. If they hardly did, the moving isn't what is slowing them.
  const heavy = rate >= LIMIT.trafficHeavy && !(has(mem.waiting) && mem.waiting < 0.02), some = rate >= LIMIT.trafficSome
  let weight, confidence
  if (full && heavy) [weight, confidence] = [95, 'sure']
  else if (full) [weight, confidence] = [75, 'likely']
  else if (tight && heavy) [weight, confidence] = [80, 'likely']
  else if (crowded) [weight, confidence] = [62, 'likely']
  else if (tight && some) [weight, confidence] = [62, 'likely']
  else if (tight) [weight, confidence] = [45, 'maybe']
  else return null

  const certain = confidence !== 'maybe'
  const evidence = [`This PC has ${gb(mem.totalBytes)} of memory, and only ${gb(mem.availableBytes)} is free for new things.`]
  if (crowded && !full && !tight) evidence[0] = W.promised(gb(mem.commitBytes), gb(mem.commitLimitBytes))
  if (some) evidence.push(`It is moving about ${mb(rate)} every second between ${W.traffic}.`)
  else if (!certain) evidence.push(W.noTraffic)
  if (mem.waiting >= 0.1) evidence.push(`Apps spent ${percent(mem.waiting)} of the last few seconds waiting for memory.`)

  const size = a => a.memoryBytes, worth = a => a && a.memoryBytes >= Math.max(0.75 * GiB, mem.totalBytes * 0.1)
  const most = list => list.sort((a, b) => size(b) - size(a))[0]
  const app = most((m.apps || []).filter(a => a.id)), hidden = most((m.apps || []).filter(a => !a.id && a.kind === 'tool'))
  let step = taskManager("See what's using memory"), culprit
  const blame = a => { culprit = about(a, gb(size(a)) + ' of memory') }
  if (worth(hidden) && size(hidden) > (app ? size(app) : 0)) { evidence.push(`A program called ${hidden.name} is using the most, about ${gb(size(hidden))}.`); blame(hidden) }
  else if (worth(app)) { evidence.push(`The biggest open app is ${app.name}, using about ${gb(size(app))}.`); step = close(app); blame(app) }
  return { cause: 'memoryFull', title: !certain ? 'Memory may be running short' : full || heavy ? 'Memory is full' : 'Memory is running short', evidence, confidence, weight, fix: step, app: culprit }
}

// Work the system does by itself. Always worth waiting for, and never something to switch off.
const CHORES = {
  indexing: [W.indexing, 'It stops by itself when it is done.'],
  scanning: [W.scanning, 'It keeps you safe, and it stops by itself when it is done.'],
  updating: W.updating,
}
function choreFindings(m) {
  if (!m.apps) return []
  const cores = Math.max((m.cpu && m.cpu.cores) || 8, 1)
  return Object.keys(CHORES).flatMap(kind => {
    const used = m.apps.filter(a => a.kind === kind).reduce((s, a) => s + a.coresUsed, 0), share = used / cores
    if (used < 0.5) return []
    return [{ cause: kind, title: CHORES[kind][0], evidence: [`This background work is using about ${percent(share)} of the processor.`, CHORES[kind][1]],
      confidence: 'likely', weight: share >= 0.25 ? 58 : share >= 0.1 ? 42 : 25, fix: fix('advice', 'Leave the PC plugged in and let it finish.') }]
  })
}

function cpuFindings(m, chores) {
  const cpu = m.cpu
  if (!cpu || !(cpu.cores > 0)) return []
  const out = [], apps = (m.apps || []).filter(a => !CHORES[a.kind]).sort((a, b) => b.coresUsed - a.coresUsed)
  const top = apps.find(a => a.kind !== 'system')
  if (top) {
    const share = top.coresUsed / cpu.cores
    const weight = share >= 0.5 ? 78 : share >= 0.25 && cpu.busy >= LIMIT.cpuBusy ? 58 : share >= 0.25 ? 42 : top.coresUsed >= 0.9 ? 25 : 0
    if (weight) {
      const mild = weight < LIMIT.problem, who = top.kind === 'tool' ? `A program called ${top.name}` : top.name
      out.push({ cause: 'busyApp', title: mild ? `${who} is working hard` : `${who} is using a lot of the processor`,
        evidence: [`It is using about ${percent(share)} of this PC's processing power.`, mild ? 'There is plenty left for other apps, but it will use more battery.' : "That's fine if you asked it to do something big."],
        confidence: weight >= 78 ? 'sure' : 'likely', weight, fix: top.id ? close(top) : taskManager(W.listTitle), app: about(top, percent(share) + ' of the processor') })
    }
  }
  const system = apps.find(a => a.kind === 'system')
  if (system && system.coresUsed / cpu.cores >= 0.25) out.push({ cause: 'systemBusy', title: W.systemBusy,
    evidence: [`${W.systemPart(system.name)} is using about ${percent(system.coresUsed / cpu.cores)} of the processor.`, 'This usually passes.'],
    confidence: 'maybe', weight: cpu.busy >= LIMIT.cpuBusy ? 48 : 30, fix: fix('advice', 'Give it a few minutes, then check again.') })
  const explained = out.concat(chores).some(f => f.weight >= 48)
  if (cpu.busy >= LIMIT.cpuHigh && !explained) out.push({ cause: 'busyOverall', title: 'Too many things are running at once',
    evidence: [`The processor is ${percent(cpu.busy)} busy, and no single app stands out.`], confidence: 'likely', weight: 60, fix: taskManager("See what's running") })
  else if (!out.length && !explained && cpu.busy >= LIMIT.cpuBusy) out.push({ cause: 'busyOverall', title: 'The processor is fairly busy',
    evidence: [`It is ${percent(cpu.busy)} busy, shared between many things. There is still some room.`], confidence: 'maybe', weight: 30, fix: taskManager("See what's running") })
  return out
}

function browserFinding(m, trouble) {
  const b = (m.apps || []).filter(a => a.kind === 'browser').sort((x, y) => y.memoryBytes - x.memoryBytes)[0], total = m.memory ? m.memory.totalBytes : Infinity
  if (!b || !(b.pageProcesses >= 40 || (b.memoryBytes >= 2 * GiB && b.memoryBytes >= total * 0.3))) return null
  return { cause: 'browserHeavy', title: `${b.name} has a lot open`,
    evidence: [`It is running ${b.pageProcesses} page processes for tabs and extensions, using about ${gb(b.memoryBytes)} of memory.`],
    confidence: trouble ? 'likely' : 'maybe', weight: trouble ? 55 : 20, fix: fix('advice', `Close tabs you don't need in ${b.name}.`), app: about(b) }
}

function diskFinding(d, trouble) {
  const free = d.freeBytes, weight = free < 1.5 * GiB ? 85 : free < LIMIT.diskTiny ? 68 : free < LIMIT.diskLow && free / d.totalBytes < 0.1 ? 45 : 0
  if (!weight) return null
  return { cause: 'diskFull', title: 'The disk is almost full',
    evidence: [`${gb(free)} is free out of ${gb(d.totalBytes)}.`, trouble ? W.diskTrouble : W.disk],
    confidence: weight >= 85 ? 'sure' : weight >= 60 ? 'likely' : 'maybe', weight,
    fix: fix('storage', W.storageTitle, W.storage) }
}

// The five biggest things a person could do something about. The system's own parts are left out.
function pileOf(m, disk, diskLeads) {
  const memory = m.memory ? m.memory.totalBytes : Infinity, cores = Math.max((m.cpu && m.cpu.cores) || 8, 1)
  let out = (m.apps || []).filter(a => a.kind !== 'system' && !CHORES[a.kind]).flatMap(a => {
    const held = a.memoryBytes / memory, work = a.coresUsed / cores, busy = work >= 0.15 && work > held
    if (held < 0.03 && !busy) return []
    return [{ id: a.id || 'program:' + a.name, name: a.name, kind: a.id ? 'app' : 'program', share: Math.min(1, busy ? work : held), amount: busy ? percent(work) + ' of processor' : gb(a.memoryBytes), isBusy: busy,
      fix: a.id ? close(a) : fix('taskManager', W.listTitle, W.listOne(a.name)) }]
  }).sort((a, b) => b.share - a.share || (a.id < b.id ? -1 : 1)).slice(0, 5)
  if (disk && disk.weight >= LIMIT.problem) {
    const full = { id: 'disk', name: 'Full disk', kind: 'disk', share: 1 - m.disk.freeBytes / m.disk.totalBytes, amount: gb(m.disk.freeBytes) + ' free', isBusy: false, fix: disk.fix }
    out = diskLeads ? [full, ...out.slice(0, 4)] : [...out.slice(0, 4), full]
  }
  return out
}

// A missing reading means "could not check". It is never treated as fine.
function diagnose(m) {
  const found = [], fine = [], missing = []
  const memory = memoryFinding(m), trouble = !!memory && memory.weight >= LIMIT.problem
  if (memory) found.push(memory)
  if (!m.memory) missing.push('Memory'); else if (!memory) fine.push('Memory')

  const chores = choreFindings(m), cpu = cpuFindings(m, chores)
  found.push(...cpu, ...chores)
  if (!m.cpu) missing.push('Processor'); else if (!cpu.length) fine.push('Processor')
  if (!m.apps) missing.push('Open apps'); else if (!chores.length) fine.push(W.ownWork)

  const browser = browserFinding(m, trouble)
  if (browser) found.push(browser)

  let disk = null
  if (m.disk && m.disk.totalBytes > 0) { disk = diskFinding(m.disk, trouble); if (disk) found.push(disk); else fine.push('Disk space') } else missing.push('Disk space')

  // Windows has no dependable reading without administrator rights. Linux counts how often the processor held itself back.
  if (!has(m.slowedByHeat)) missing.push('Heat')
  else if (!m.slowedByHeat) fine.push('Heat')
  else found.push({ cause: 'hot', title: "It's hot, so it slowed itself down", evidence: ['The processor held itself back to cool down while I was watching.'], confidence: 'sure', weight: 82, fix: fix('advice', 'Put it on a hard, flat surface and let it cool.') })

  if (!has(m.batterySaver)) missing.push('Power mode')
  else if (!m.batterySaver) fine.push('Power mode')
  else found.push({ cause: 'batterySaver', title: W.saver, evidence: [W.saverWhy], confidence: 'likely', weight: m.cpu && m.cpu.busy >= LIMIT.cpuBusy ? 60 : 45,
    fix: fix('battery', root.LapDocOS === 'linux' ? 'Open Power settings' : 'Open Battery settings', W.saverFix) })

  if (!has(m.uptimeDays)) missing.push('Last restart')
  else if (m.uptimeDays >= 14) found.push({ cause: 'longUptime', title: 'It has not restarted in a while',
    evidence: [`The last restart was ${Math.floor(m.uptimeDays)} days ago.`, ...W.restart],
    confidence: 'maybe', weight: trouble ? 35 : m.uptimeDays >= 30 ? 25 : 15, fix: fix('advice', W.restartFix) })

  if (!has(m.startupApps)) missing.push('Startup apps')
  else if (m.startupApps >= 12) found.push({ cause: 'startupApps', title: 'Many apps start by themselves', evidence: [W.startup(m.startupApps), "I can't tell how much each one slows things down."],
    confidence: 'maybe', weight: 20, fix: fix('startup', 'Open Startup settings', W.startupFix) })

  // Hardware is only ever blamed when it is visibly the limit right now.
  if (trouble && m.memory.totalBytes <= 8.5 * GiB) found.push({ cause: 'smallMemory', title: "This PC is small for what's open",
    evidence: [`It has ${gb(m.memory.totalBytes)} of memory.`, 'It should be quicker with fewer things open at once. Some laptops also let you add more memory.'],
    confidence: SURE[memory.confidence] < 1 ? 'maybe' : 'likely', weight: 38, fix: fix('advice', 'Keep fewer apps and tabs open at the same time.') })

  found.sort((a, b) => b.weight - a.weight || SURE[b.confidence] - SURE[a.confidence] || (a.cause < b.cause ? -1 : 1))
  found.forEach(f => { f.impact = impact(f) })
  const lead = found[0], rest = { checkedAndFine: fine, couldNotCheck: missing, pile: [] }
  if (lead && lead.weight >= LIMIT.problem) return { ...rest, verdict: 'problem', mood: lead.weight >= 85 ? 'verySick' : lead.weight >= 60 ? 'sick' : 'tired', headline: lead.title, detail: '', lead, others: found.slice(1), pile: pileOf(m, disk, lead.cause === 'diskFull') }
  // Without memory and processor readings there is no basis for "all good".
  if (!m.memory || !m.cpu) return { ...rest, verdict: 'unsure', mood: 'sleeping', headline: "I'm not sure", detail: "I couldn't read enough to give you an honest answer. I found nothing wrong in the parts I could check.", lead: null, others: found }
  return { ...rest, verdict: 'healthy', mood: 'healthy', headline: 'Nothing is wrong right now', lead: null, others: found, pile: pileOf(m, disk, false),
    detail: `I watched for ${Math.round(m.seconds || 6)} seconds and saw nothing slowing this PC. If it feels slow later, check again while it's happening.` }
}

// ---- the answer as a person should meet it: one problem first, then what else, then the small print.
// Nothing from the diagnosis is dropped. It is only put where it can be opened. The same as Sources/Diagnosis/Answer.swift.

const SURENESS = { sure: "I'm sure this is slowing it down.", likely: 'This is probably the main reason.', maybe: "This could be the reason, but I'm not certain." }
const isProblem = f => f.weight >= LIMIT.problem

// "Edge is using about 3.2 GB of memory and has a lot open."
function shortReason(lead, same) {
  const every = [lead, ...same], uses = every.map(f => f.app && f.app.uses).filter(Boolean)
  if (!uses.length) return lead.evidence[0] || ''
  let does = 'is using about ' + uses.join(' and ')
  if (uses.length < every.length) does += (uses.length === 1 ? ' and ' : ', and ') + 'has a lot open'
  return `${lead.title.includes(lead.app.name) ? 'It' : lead.app.who} ${does}.`
}
function topic(group) {
  const [f] = group, fixes = []
  for (const g of group) if (!fixes.some(x => x.title === g.fix.title)) fixes.push(g.fix)
  return { id: f.app ? 'app:' + f.app.id : f.cause, title: group.length > 1 ? `${f.app.name}: ${group.length} things` : f.title, fixes,
    reasons: [...group.flatMap(g => g.evidence), ...(f.confidence === 'maybe' && isProblem(f) ? ["I'm not certain this is slowing it down."] : [])] }
}
function answer(d) {
  const { lead, others, couldNotCheck: missing } = d
  // Everything about the main app belongs to the main answer, so it is never listed again below.
  const mine = lead && lead.app ? others.filter(f => f.app && f.app.id === lead.app.id) : [], groups = []
  for (const f of others) if (!mine.includes(f)) { const g = f.app && groups.find(g => g[0].app && g[0].app.id === f.app.id); if (g) g.push(f); else groups.push([f]) }
  const cut = d.detail.indexOf('. '), parts = cut < 0 ? [d.detail] : [d.detail.slice(0, cut + 1), d.detail.slice(cut + 2)]
  const blind = missing.some(s => ['Memory', 'Processor', 'Open apps'].includes(s))
  let doubt = null
  if (lead) doubt = lead.confidence === 'maybe' ? SURENESS.maybe : blind ? "I couldn't check everything, so there may be another reason." : null
  else if (d.verdict === 'healthy' && missing.length) doubt = String(missing) === 'Heat' ? W.noHeat : "I couldn't check everything."
  return { headline: d.headline, reason: lead ? shortReason(lead, mine.filter(isProblem)) : parts[0], doubt, fix: lead ? lead.fix : null, more: groups.filter(g => g.some(isProblem)).map(topic),
    details: { why: lead ? [...lead.evidence, ...mine.flatMap(f => [...f.evidence, ...(f.fix.action === 'advice' ? [f.fix.title] : [])])] : parts.slice(1), sureness: lead ? SURENESS[lead.confidence] : null,
      tips: groups.filter(g => !g.some(isProblem)).map(topic), fine: d.checkedAndFine, missing } }
}

// Made-up readings for pictures and design work. Always labelled in the window.
const EXAMPLES = ['healthy', 'memory', 'disk', 'busy', 'unsure', 'several']
function example(name, closed = []) {
  const app = (id, name, gib, o = {}) => ({ id: 'example.' + id, name, kind: 'app', coresUsed: 0, memoryBytes: gib * GiB, pageProcesses: 0, ...o })
  const m = { memory: { totalBytes: 8 * GiB, availableBytes: 3.6 * GiB, commitBytes: 6 * GiB, commitLimitBytes: 12 * GiB, trafficBytesPerSecond: 0.2 * MiB, low: false }, cpu: { cores: 8, busy: 0.14 },
    apps: [app('browser', W.example.browser, 1.1, { kind: 'browser', coresUsed: 0.2, pageProcesses: 9 }), app('music', W.example.music, 0.5), app('notes', W.example.notes, 0.3)],
    disk: { totalBytes: 237 * GiB, freeBytes: 96 * GiB }, batterySaver: false, uptimeDays: 4, startupApps: 5, machine: { chip: 'Intel Core i5' }, seconds: 6 }
  if (name === 'memory') {
    m.memory = { totalBytes: 8 * GiB, availableBytes: 0.3 * GiB, commitBytes: 13 * GiB, commitLimitBytes: 16 * GiB, trafficBytesPerSecond: 64 * MiB, low: false }
    m.apps = [app('browser', W.example.browser, 3.2, { kind: 'browser', coresUsed: 0.6, pageProcesses: 46 }), app('photos', 'Photos', 1.2), app('music', W.example.music, 0.7), app('notes', W.example.notes, 0.5)]
    m.disk.freeBytes = 11 * GiB; m.uptimeDays = 23
    if (closed.includes('example.browser')) { m.memory = { ...m.memory, availableBytes: 3.4 * GiB, commitBytes: 7 * GiB, trafficBytesPerSecond: 0.2 * MiB }; m.disk.freeBytes = 25 * GiB }
  }
  if (name === 'disk') m.disk.freeBytes = 3.1 * GiB
  if (name === 'busy') { m.cpu.busy = closed.length ? 0.12 : 0.82; m.apps = [app('export', 'Video Export', 1, { coresUsed: 5.1 })] }
  if (name === 'unsure') m.memory = null
  if (name === 'several') {     // three of the problems come from the same app
    m.memory = { totalBytes: 8 * GiB, availableBytes: 0.35 * GiB, commitBytes: 12 * GiB, commitLimitBytes: 16 * GiB, trafficBytesPerSecond: 48 * MiB, low: false }; m.cpu.busy = 0.71
    m.apps = [app('browser', W.example.browser, 3.4, { kind: 'browser', coresUsed: 2.6, pageProcesses: 52 }), app('photos', 'Photos', 1.1), app('music', W.example.music, 0.6), app('notes', W.example.notes, 0.4)]
    m.disk.freeBytes = 11 * GiB; m.batterySaver = true; m.uptimeDays = 23; m.startupApps = 14
    if (closed.includes('example.browser')) { m.memory = { ...m.memory, availableBytes: 3.4 * GiB, commitBytes: 7 * GiB, trafficBytesPerSecond: 0.2 * MiB }; m.cpu.busy = 0.12 }
  }
  m.apps = m.apps.filter(a => !closed.includes(a.id))
  return m
}

root.Rules = { words: W, diagnose, answer, example, EXAMPLES, LIMIT, GiB, MiB, gb, mb, percent }
if (typeof module !== 'undefined') module.exports = root.Rules
})(typeof window === 'undefined' ? globalThis : window)
