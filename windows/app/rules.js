// Turns readings into a diagnosis: what was found, and which of it matters most.
// Pure: the same readings in give the same diagnosis out. It opens, closes and changes nothing.
//
// How to read it: start at diagnose(), near the end. It asks one small function about each part of the PC.
// Each of those returns a finding, or null when that part is fine:
//   cause       a short name for the code
//   title       what a person reads first
//   evidence    the readings behind it, as sentences
//   confidence  'maybe', 'likely' or 'sure'
//   weight      how much it matters, from 0 to 100. The heaviest finding becomes the answer.
//   fix         what the person can do about it
//   app         the app it is about, if there is one
//
// The same ideas as Sources/Diagnosis on the Mac, with limits chosen again for Windows and Linux.
(function (root) {
'use strict'

const Words = root.Words
const MiB = 1048576
const GiB = 1073741824

// These limits are judgement calls. They are kept in one place so they can be argued about.
const LIMIT = {
  problem: 40,                      // below this weight a finding is only a side note
  memoryTight: 0.10,                // share of memory still available
  memoryFull: 0.05,
  promisedHigh: 0.92,               // memory promised to apps, out of memory and page file together
  trafficHeavy: 20 * MiB,           // bytes a second between memory and disk
  trafficSome: 4 * MiB,
  waitingLong: 0.20,                // share of the time apps stood still for lack of memory (Linux only)
  diskTiny: 5 * GiB,
  diskLow: 15 * GiB,
  cpuHigh: 0.85,                    // share of the whole processor
  cpuBusy: 0.60,
}
// From these weights up, the bunny looks sick or very sick.
const SICK = 60
const VERY_SICK = 85

const CONFIDENCE_ORDER = { maybe: 0, likely: 1, sure: 2 }
const DEFAULT_CORES = 8             // when the processor couldn't be read
const PILE_SIZE = 5

// ---- numbers as people write them

// One decimal for small numbers, none for big or whole ones: 3.4, 4, 27.
const trim = value => {
  const rounded = Math.round(value * 10) / 10
  const isWhole = rounded === Math.round(rounded)
  return rounded >= 20 || isWhole ? String(Math.round(rounded)) : rounded.toFixed(1)
}
// A GB here is 1024 x 1024 x 1024 bytes, the way Windows and most Linux system monitors count memory.
const gb = bytes => trim(bytes / GiB) + ' GB'
const mb = bytes => Math.round(bytes / MiB) + ' MB'
const percent = share => Math.round(share * 100) + '%'

const isKnown = value => value !== null && value !== undefined
const coresOf = m => Math.max((m.cpu && m.cpu.cores) || DEFAULT_CORES, 1)

// ---- what a person can do about it

const fix = (action, title, explanation = '', id) => ({ action, title, explanation, id })
const advice = title => fix('advice', title)
const openTaskManager = title => fix('taskManager', title, Words.list)

function closeApp(app) {
  const { name, id } = app
  // On Linux some apps can't be asked from outside, and the readings say which.
  if (app.canClose === false) {
    const why = `I can't ask ${name} to close on this system. Save your work, then close it with its own X.`
    return fix('advice', `Close ${name} yourself if you don't need it.`, why, id)
  }
  const sameAs = app.quits ? 'choosing Quit in its menu' : 'pressing its X'
  const explanation = `This asks ${name} to close, the same as ${sameAs}. It may ask you to save first. ` +
    `If you still need ${name}, close some of its windows or tabs instead.`
  return fix('close', 'Close ' + name, explanation, id)
}

// The app a finding is about, so its problems can be shown together. `uses` is what it takes, in a few words.
const about = (app, uses) => ({
  id: app.id || 'program:' + app.name,
  name: app.name,
  who: app.id ? app.name : 'A program called ' + app.name,
  uses,
})

// ---- memory

// Lots of memory in use is normal, and so is reading files from the disk. Only the two together are trouble.
function memoryState(memory) {
  const left = memory.availableBytes / memory.totalBytes
  const traffic = memory.trafficBytesPerSecond || 0
  const promised = memory.commitLimitBytes ? memory.commitBytes / memory.commitLimitBytes : 0
  // Linux also says how long apps stood still for memory.
  // If they hardly did, the moving isn't what slows them.
  const hardlyWaited = isKnown(memory.waiting) && memory.waiting < 0.02
  return {
    traffic,
    full: left < LIMIT.memoryFull || memory.low === true || memory.waiting >= LIMIT.waitingLong,
    tight: left < LIMIT.memoryTight,
    crowded: promised >= LIMIT.promisedHigh,
    heavy: traffic >= LIMIT.trafficHeavy && !hardlyWaited,
    some: traffic >= LIMIT.trafficSome,
  }
}

function judgeMemory({ full, tight, crowded, heavy, some }) {
  if (full && heavy) return { weight: 95, confidence: 'sure' }
  if (full) return { weight: 75, confidence: 'likely' }
  if (tight && heavy) return { weight: 80, confidence: 'likely' }
  if (crowded) return { weight: 62, confidence: 'likely' }
  if (tight && some) return { weight: 62, confidence: 'likely' }
  if (tight) return { weight: 45, confidence: 'maybe' }
  return null
}

function memoryFinding(m) {
  const memory = m.memory
  if (!memory) return null
  const state = memoryState(memory)
  const judgement = judgeMemory(state)
  if (!judgement) return null

  const { weight, confidence } = judgement
  const isCertain = confidence !== 'maybe'
  const onlyPromised = state.crowded && !state.full && !state.tight
  const evidence = [
    onlyPromised
      ? Words.promised(gb(memory.commitBytes), gb(memory.commitLimitBytes))
      : `This PC has ${gb(memory.totalBytes)} of memory, ` +
        `and only ${gb(memory.availableBytes)} is free for new things.`,
  ]
  if (state.some) {
    evidence.push(`It is moving about ${mb(state.traffic)} every second between ${Words.traffic}.`)
  } else if (!isCertain) {
    evidence.push(Words.noTraffic)
  }
  if (memory.waiting >= 0.1) {
    evidence.push(`Apps spent ${percent(memory.waiting)} of the last few seconds waiting for memory.`)
  }

  let title = 'Memory is running short'
  if (!isCertain) title = 'Memory may be running short'
  else if (state.full || state.heavy) title = 'Memory is full'

  const user = biggestMemoryUser(m)
  if (user) evidence.push(user.sentence)
  return {
    cause: 'memoryFull', title, evidence, confidence, weight,
    fix: user ? user.fix : openTaskManager("See what's using memory"),
    app: user ? about(user.app, gb(user.app.memoryBytes) + ' of memory') : undefined,
  }
}

// The app or hidden program using the most memory, if it uses enough to be worth naming.
function biggestMemoryUser(m) {
  const enough = Math.max(0.75 * GiB, m.memory.totalBytes * 0.1)
  const isWorthNaming = app => app && app.memoryBytes >= enough
  const biggest = list => list.sort((a, b) => b.memoryBytes - a.memoryBytes)[0]
  const apps = m.apps || []
  const app = biggest(apps.filter(a => a.id))
  const hidden = biggest(apps.filter(a => !a.id && a.kind === 'tool'))

  if (isWorthNaming(hidden) && hidden.memoryBytes > (app ? app.memoryBytes : 0)) {
    return {
      app: hidden,
      sentence: `A program called ${hidden.name} is using the most, about ${gb(hidden.memoryBytes)}.`,
      fix: openTaskManager("See what's using memory"),
    }
  }
  if (isWorthNaming(app)) {
    return {
      app,
      sentence: `The biggest open app is ${app.name}, using about ${gb(app.memoryBytes)}.`,
      fix: closeApp(app),
    }
  }
  return null
}

// ---- the processor

// Work the system does by itself: [title, what to expect].
// Always worth waiting for, and never something to switch off.
const CHORES = {
  indexing: [Words.indexing, 'It stops by itself when it is done.'],
  scanning: [Words.scanning, 'It keeps you safe, and it stops by itself when it is done.'],
  updating: Words.updating,
}

function choreFindings(m) {
  if (!m.apps) return []
  const findings = []
  for (const kind of Object.keys(CHORES)) {
    const coresUsed = m.apps.filter(a => a.kind === kind).reduce((sum, a) => sum + a.coresUsed, 0)
    if (coresUsed < 0.5) continue
    const share = coresUsed / coresOf(m)
    const [title, expectation] = CHORES[kind]
    findings.push({
      cause: kind, title,
      evidence: [`This background work is using about ${percent(share)} of the processor.`, expectation],
      confidence: 'likely',
      weight: share >= 0.25 ? 58 : share >= 0.1 ? 42 : 25,
      fix: advice('Leave the PC plugged in and let it finish.'),
    })
  }
  return findings
}

function cpuFindings(m, chores) {
  const cpu = m.cpu
  if (!cpu || !(cpu.cores > 0)) return []
  const apps = (m.apps || []).filter(a => !CHORES[a.kind]).sort((a, b) => b.coresUsed - a.coresUsed)
  const findings = [
    busyAppFinding(cpu, apps.find(a => a.kind !== 'system')),
    systemBusyFinding(cpu, apps.find(a => a.kind === 'system')),
  ].filter(Boolean)
  const isExplained = findings.concat(chores).some(f => f.weight >= 48)
  const overall = isExplained ? null : busyOverallFinding(cpu, findings.length > 0)
  if (overall) findings.push(overall)
  return findings
}

function busyAppFinding(cpu, app) {
  if (!app) return null
  const share = app.coresUsed / cpu.cores
  let weight = 0
  if (share >= 0.5) weight = 78
  else if (share >= 0.25) weight = cpu.busy >= LIMIT.cpuBusy ? 58 : 42
  else if (app.coresUsed >= 0.9) weight = 25      // one core flat out, with others to spare
  if (!weight) return null

  const isMild = weight < LIMIT.problem
  const who = app.kind === 'tool' ? `A program called ${app.name}` : app.name
  return {
    cause: 'busyApp',
    title: isMild ? `${who} is working hard` : `${who} is using a lot of the processor`,
    evidence: [
      `It is using about ${percent(share)} of this PC's processing power.`,
      isMild
        ? 'There is plenty left for other apps, but it will use more battery.'
        : "That's fine if you asked it to do something big.",
    ],
    confidence: weight >= 78 ? 'sure' : 'likely',
    weight,
    fix: app.id ? closeApp(app) : openTaskManager(Words.listTitle),
    app: about(app, percent(share) + ' of the processor'),
  }
}

function systemBusyFinding(cpu, part) {
  const share = part ? part.coresUsed / cpu.cores : 0
  if (share < 0.25) return null
  return {
    cause: 'systemBusy', title: Words.systemBusy,
    evidence: [
      `${Words.systemPart(part.name)} is using about ${percent(share)} of the processor.`,
      'This usually passes.',
    ],
    confidence: 'maybe',
    weight: cpu.busy >= LIMIT.cpuBusy ? 48 : 30,
    fix: advice('Give it a few minutes, then check again.'),
  }
}

// Busy, but no app or chore explains it.
function busyOverallFinding(cpu, foundSomething) {
  const seeWhatRuns = openTaskManager("See what's running")
  if (cpu.busy >= LIMIT.cpuHigh) {
    return {
      cause: 'busyOverall', title: 'Too many things are running at once',
      evidence: [`The processor is ${percent(cpu.busy)} busy, and no single app stands out.`],
      confidence: 'likely', weight: 60, fix: seeWhatRuns,
    }
  }
  if (cpu.busy >= LIMIT.cpuBusy && !foundSomething) {
    return {
      cause: 'busyOverall', title: 'The processor is fairly busy',
      evidence: [`It is ${percent(cpu.busy)} busy, shared between many things. There is still some room.`],
      confidence: 'maybe', weight: 30, fix: seeWhatRuns,
    }
  }
  return null
}

// ---- the browser and the disk

function browserFinding(m, memoryTrouble) {
  const browsers = (m.apps || []).filter(a => a.kind === 'browser')
  const browser = browsers.sort((a, b) => b.memoryBytes - a.memoryBytes)[0]
  if (!browser) return null
  const total = m.memory ? m.memory.totalBytes : Infinity
  const isBig = browser.memoryBytes >= 2 * GiB && browser.memoryBytes >= total * 0.3
  if (!(browser.pageProcesses >= 40 || isBig)) return null
  return {
    cause: 'browserHeavy', title: `${browser.name} has a lot open`,
    evidence: [
      `It is running ${browser.pageProcesses} page processes for tabs and extensions, ` +
      `using about ${gb(browser.memoryBytes)} of memory.`,
    ],
    confidence: memoryTrouble ? 'likely' : 'maybe',
    weight: memoryTrouble ? 55 : 20,
    fix: advice(`Close tabs you don't need in ${browser.name}.`),
    app: about(browser),
  }
}

function diskFinding(disk, memoryTrouble) {
  const free = disk.freeBytes
  let weight = 0
  if (free < 1.5 * GiB) weight = 85
  else if (free < LIMIT.diskTiny) weight = 68
  else if (free < LIMIT.diskLow && free / disk.totalBytes < 0.1) weight = 45
  if (!weight) return null
  return {
    cause: 'diskFull', title: 'The disk is almost full',
    evidence: [
      `${gb(free)} is free out of ${gb(disk.totalBytes)}.`,
      memoryTrouble ? Words.diskTrouble : Words.disk,
    ],
    confidence: weight >= 85 ? 'sure' : weight >= 60 ? 'likely' : 'maybe',
    weight,
    fix: fix('storage', Words.storageTitle, Words.storage),
  }
}

// ---- heat, power, restarting and starting up

const hotFinding = () => ({
  cause: 'hot', title: "It's hot, so it slowed itself down",
  evidence: ['The processor held itself back to cool down while I was watching.'],
  confidence: 'sure', weight: 82,
  fix: advice('Put it on a hard, flat surface and let it cool.'),
})

const saverFinding = cpu => ({
  cause: 'batterySaver', title: Words.saver,
  evidence: [Words.saverWhy],
  confidence: 'likely',
  weight: cpu && cpu.busy >= LIMIT.cpuBusy ? 60 : 45,
  fix: fix('battery', Words.saverTitle, Words.saverFix),
})

const uptimeFinding = (days, memoryTrouble) => days < 14 ? null : {
  cause: 'longUptime', title: 'It has not restarted in a while',
  evidence: [`The last restart was ${Math.floor(days)} days ago.`, ...Words.restart],
  confidence: 'maybe',
  weight: memoryTrouble ? 35 : days >= 30 ? 25 : 15,
  fix: advice(Words.restartFix),
}

const startupFinding = count => count < 12 ? null : {
  cause: 'startupApps', title: 'Many apps start by themselves',
  evidence: [Words.startup(count), "I can't tell how much each one slows things down."],
  confidence: 'maybe', weight: 20,
  fix: fix('startup', 'Open Startup settings', Words.startupFix),
}

// Hardware is only ever blamed when it is visibly the limit right now.
const smallMemoryFinding = (memory, memoryConfidence) => memory.totalBytes > 8.5 * GiB ? null : {
  cause: 'smallMemory', title: "This PC is small for what's open",
  evidence: [
    `It has ${gb(memory.totalBytes)} of memory.`,
    'It should be quicker with fewer things open at once. Some laptops also let you add more memory.',
  ],
  confidence: memoryConfidence === 'maybe' ? 'maybe' : 'likely', weight: 38,
  fix: advice('Keep fewer apps and tabs open at the same time.'),
}

// ---- what lands on the bunny's head

// The five biggest things a person could do something about. The system's own parts are left out.
function pileOf(m, disk, diskLeads) {
  const totalMemory = m.memory ? m.memory.totalBytes : Infinity
  const loads = []
  for (const app of m.apps || []) {
    if (app.kind === 'system' || CHORES[app.kind]) continue
    const memoryShare = app.memoryBytes / totalMemory
    const cpuShare = app.coresUsed / coresOf(m)
    const isBusy = cpuShare >= 0.15 && cpuShare > memoryShare
    if (memoryShare < 0.03 && !isBusy) continue
    loads.push({
      id: app.id || 'program:' + app.name,
      name: app.name,
      kind: app.id ? 'app' : 'program',
      share: Math.min(1, isBusy ? cpuShare : memoryShare),
      amount: isBusy ? percent(cpuShare) + ' of processor' : gb(app.memoryBytes),
      isBusy,
      fix: app.id ? closeApp(app) : fix('taskManager', Words.listTitle, Words.listOne(app.name)),
    })
  }
  loads.sort((a, b) => b.share - a.share || (a.id < b.id ? -1 : 1))
  if (!disk || disk.weight < LIMIT.problem) return loads.slice(0, PILE_SIZE)

  const fullDisk = {
    id: 'disk', name: 'Full disk', kind: 'disk',
    share: 1 - m.disk.freeBytes / m.disk.totalBytes,
    amount: gb(m.disk.freeBytes) + ' free',
    isBusy: false, fix: disk.fix,
  }
  const others = loads.slice(0, PILE_SIZE - 1)
  return diskLeads ? [fullDisk, ...others] : [...others, fullDisk]
}

// ---- the whole diagnosis

function impactOf(finding) {
  if (finding.confidence === 'sure') return 'Slowing it down'
  if (finding.confidence === 'likely') return 'Probably slowing it'
  return finding.weight >= LIMIT.problem ? 'Might be slowing it' : 'Just a note'
}

// Heaviest first, then the surest, then by name so that the order never changes by chance.
const byImportance = (a, b) =>
  b.weight - a.weight ||
  CONFIDENCE_ORDER[b.confidence] - CONFIDENCE_ORDER[a.confidence] ||
  (a.cause < b.cause ? -1 : 1)

// A missing reading means "could not check". It is never treated as fine.
function diagnose(m) {
  const found = []
  const fine = []
  const missing = []

  // Memory first: several other rules depend on it.
  const memory = memoryFinding(m)
  const memoryTrouble = !!memory && memory.weight >= LIMIT.problem
  if (memory) found.push(memory)
  if (!m.memory) missing.push('Memory')
  else if (!memory) fine.push('Memory')

  const chores = choreFindings(m)
  const cpu = cpuFindings(m, chores)
  found.push(...cpu, ...chores)
  if (!m.cpu) missing.push('Processor')
  else if (!cpu.length) fine.push('Processor')
  if (!m.apps) missing.push('Open apps')
  else if (!chores.length) fine.push(Words.ownWork)

  const browser = browserFinding(m, memoryTrouble)
  if (browser) found.push(browser)

  const canReadDisk = m.disk && m.disk.totalBytes > 0
  const disk = canReadDisk ? diskFinding(m.disk, memoryTrouble) : null
  if (disk) found.push(disk)
  else if (canReadDisk) fine.push('Disk space')
  else missing.push('Disk space')

  // Windows has no dependable reading of heat without administrator rights.
  // Linux counts how often the processor held itself back.
  if (!isKnown(m.slowedByHeat)) missing.push('Heat')
  else if (m.slowedByHeat) found.push(hotFinding())
  else fine.push('Heat')

  if (!isKnown(m.batterySaver)) missing.push('Power mode')
  else if (m.batterySaver) found.push(saverFinding(m.cpu))
  else fine.push('Power mode')

  const uptime = isKnown(m.uptimeDays) ? uptimeFinding(m.uptimeDays, memoryTrouble) : null
  if (uptime) found.push(uptime)
  if (!isKnown(m.uptimeDays)) missing.push('Last restart')

  const startup = isKnown(m.startupApps) ? startupFinding(m.startupApps) : null
  if (startup) found.push(startup)
  if (!isKnown(m.startupApps)) missing.push('Startup apps')

  const small = memoryTrouble ? smallMemoryFinding(m.memory, memory.confidence) : null
  if (small) found.push(small)

  found.sort(byImportance)
  for (const finding of found) finding.impact = impactOf(finding)
  return { ...verdictOf(m, found, disk), checkedAndFine: fine, couldNotCheck: missing }
}

// A problem, nothing wrong, or not sure.
function verdictOf(m, found, disk) {
  const [heaviest, ...others] = found
  if (heaviest && heaviest.weight >= LIMIT.problem) {
    const { weight } = heaviest
    return {
      verdict: 'problem',
      mood: weight >= VERY_SICK ? 'verySick' : weight >= SICK ? 'sick' : 'tired',
      headline: heaviest.title, detail: '',
      lead: heaviest, others,
      pile: pileOf(m, disk, heaviest.cause === 'diskFull'),
    }
  }
  // Without memory and processor readings there is no basis for "all good".
  if (!m.memory || !m.cpu) {
    return {
      verdict: 'unsure', mood: 'sleeping',
      headline: "I'm not sure",
      detail: "I couldn't read enough to give you an honest answer. " +
        'I found nothing wrong in the parts I could check.',
      lead: null, others: found, pile: [],
    }
  }
  const seconds = Math.round(m.seconds || 6)
  return {
    verdict: 'healthy', mood: 'healthy',
    headline: 'Nothing is wrong right now',
    detail: `I watched for ${seconds} seconds and saw nothing slowing this PC. ` +
      "If it feels slow later, check again while it's happening.",
    lead: null, others: found, pile: pileOf(m, disk, false),
  }
}

root.Rules = { words: Words, diagnose, LIMIT, GiB, MiB, gb, mb, percent }
})(typeof window === 'undefined' ? globalThis : window)
