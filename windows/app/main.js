// Starts the window, runs a check, and asks before doing anything.
//
// One check, in order: check() asks the program around the page to watch the PC. While it watches, it sends
// "beat" messages, and heardBeat() draws them. At the end it sends "readings", and finish() gives those to
// rules.js, puts the biggest apps on the bunny's head and shows the answer.
'use strict'

// ---- a check

const BEAT_MS = 200                  // a new reading comes this often
const EXAMPLE_BEATS = 18
const live = { beats: [], last: 0, length: 6, disk: '', timer: 0 }      // the readings while it watches

// `because` is why it checks again, shown with the new answer.
function check(because = '') {
  if (state.phase === 'checking') return
  state.phase = 'checking'
  state.reason = because
  state.note = ''
  state.stuck = null
  live.beats = []
  live.last = performance.now()
  live.length = exampleName ? EXAMPLE_BEATS * BEAT_MS / 1000 : 6
  live.disk = ''

  for (const item of pile.items) pile.remove(item.id)
  bunny.setMood('healthy', bunny.calm || !isAwake(), false)
  bunny.onlyIdle = 'earFlick'      // anything bigger would take the eye off the graphs
  if (!bunny.calm) bunny.play('look')
  show()
  if (!isAwake()) {
    pile.clear()
    paint()
  }
  stir()
  if (exampleName) playExample()
  else send({ do: 'check' })
}

// Pretends to watch: readings that wander around the example's own.
function playExample() {
  const readings = Rules.example(exampleName, closedExamples)
  const { cpu, memory, disk } = readings
  let count = 0
  clearInterval(live.timer)
  live.timer = setInterval(() => {
    count++
    const wander = 1 + .25 * Math.sin(count * 1.9) + .18 * Math.sin(count * .83)
    heardBeat({
      busy: Math.min(1, cpu.busy * wander),
      traffic: memory ? memory.trafficBytesPerSecond * wander : null,
      freeBytes: count > 5 ? disk.freeBytes : null,
    })
    if (count < EXAMPLE_BEATS) return
    clearInterval(live.timer)
    finish(readings)
  }, BEAT_MS)
}

function heardBeat(reading) {
  live.beats.push(reading)
  live.last = performance.now()
  if (reading.freeBytes) live.disk = `${Math.round(reading.freeBytes / Rules.GiB)} GB of disk space free`
  const count = live.beats.length
  look(300 + count * 12, -330 + 90 * Math.sin(count * .7))      // it watches the pencil draw
  showLiveNumbers(reading)
}

function finish(readings) {
  const answer = Rules.diagnose(readings)
  state.answer = answer
  state.phase = 'done'
  state.note = state.reason
  state.machine = machineOf(readings)
  loads.clear()
  for (const load of answer.pile) loads.set(load.id, load)
  for (const app of readings.apps || []) {
    if (app.icon) Draw.addIcon(app.id, app.icon)
  }
  showOnBunny(answer)
  show()
  describe()
  paint()
  stir()
}

function machineOf({ machine, memory }) {
  const chip = machine && machine.chip
  const size = memory && Math.round(memory.totalBytes / Rules.GiB) + ' GB memory'
  return [chip, size].filter(Boolean).join(', ')
}

// Its mood, and what falls on its head.
function showOnBunny(answer) {
  const jumps = answer.mood === 'healthy' && !bunny.calm
  const diskLeads = answer.lead && answer.lead.cause === 'diskFull'
  bunny.onlyIdle = null
  bunny.gaze = null
  bunny.lookAhead()
  if (answer.mood !== bunny.mood) bunny.setMood(answer.mood, bunny.calm || !isAwake())
  const things = answer.pile.map(load => ({ ...load, half: Pile.sizeOf(load, diskLeads) }))
  pile.drop(things, jumps ? 2.1 : .3)      // after the jump, or at once
  if (bunny.calm) {                        // nothing falls: it is all there already
    for (let i = 0; i < 480; i++) moveAll(SMOOTH)
  }
  if (jumps) {
    if (isAwake()) bunny.play('binky')
    else owedJump = true
  }
}

// ---- asking first

const askBox = $('#ask')
const yesButton = $('#ask .main')
const noButton = $('#ask [value=no]')
const forceChoice = $('#ask [value=force]')
const forceNote = $('#ask .force-note')
let question = null

// `thing` is the id of what was dragged off, or null.
function askFirst(fix, thing) {
  const isOnlyAdvice = fix.action === 'advice'      // some apps can't be asked, only pointed at
  question = { fix, thing }
  $('#ask h2').textContent = fix.title
  $('#ask p').textContent = fix.explanation
  yesButton.hidden = isOnlyAdvice
  const canForce = fix.action === 'close'            // both ways to stop an app, side by side
  forceChoice.hidden = forceNote.hidden = !canForce
  yesButton.textContent = canForce ? 'Close' : fix.title         // the title says which app
  forceNote.textContent = canForce ? `Force quit stops it at once. You will lose anything you haven't saved in it.` : ''
  noButton.textContent = isOnlyAdvice ? 'OK' : 'Not now'
  askBox.showModal()
  noButton.focus()
}

askBox.addEventListener('click', event => {
  if (event.target.value) askBox.close(event.target.value)
})
askBox.addEventListener('close', () => {
  const asked = question
  const saidYes = askBox.returnValue === 'yes'
  const saidForce = askBox.returnValue === 'force'
  askBox.returnValue = ''
  question = null
  state.isDragging = false
  if (!asked) return
  const { fix, thing } = asked
  if (saidForce || (saidYes && fix.action === 'force')) {
    forceApp(fix.id)
  } else if (saidYes && fix.action === 'close') {
    closeApp(fix)
  } else {
    if (saidYes) send({ do: 'open', what: fix.action })
    if (thing) pile.putBack(thing)
  }
  stir()
})

// ---- closing an app

const closedExamples = []
const nameIn = fix => fix.title.replace('Close ', '')

function closeApp(fix) {
  const name = nameIn(fix)
  if (exampleName) return closeExample(fix.id, name)
  say(`Asked ${name} to close…`)
  send({ do: 'close', id: fix.id })
}

function forceApp(id) {
  const name = nameOf(id)
  if (exampleName) return closeExample(id, name)
  say(`Stopping ${name}…`)
  send({ do: 'force', id })
}

function closeExample(id, name) {
  closedExamples.push(id)
  heardClosed(id, 'closed', `This is an example, so ${name} wasn't really closed.`)
}

// From the button that shows when an app was asked to close and is still open.
function askToForce(id) {
  const name = nameOf(id)
  askFirst({
    action: 'force',
    id,
    title: `Force quit ${name}`,
    explanation: `This stops ${name} at once, without asking it. You will lose anything you haven't saved in it. ` +
      'Look at its window first: it may only be waiting for your answer.',
  }, null)
}

function nameOf(id) {
  const load = loads.get(id)
  if (load && load.name) return load.name
  const { answer } = state
  const findings = answer ? [answer.lead, ...answer.others].filter(Boolean) : []
  const finding = findings.find(f => f.fix.id === id)
  return (finding && nameIn(finding.fix)) || 'The app'
}

// `how` is what came of asking: closed, background, refused, gone or open.
// Whether closing it helped is something to measure, not to assume. So it checks again.
function heardClosed(id, how, because) {
  const name = nameOf(id)
  if (how === 'closed') {
    pile.remove(id)
    if (!bunny.calm) bunny.poke()
    say('Closed. Checking again…')
    setTimeout(() => check(because || `${name} has closed, so I checked again.`), 1600)
  } else {
    pile.putBack(id)
    say(whyNotClosed(name, how), how === 'open' ? id : null)
  }
  stir()
}

function heardForced(id, how) {
  const name = nameOf(id)
  if (how === 'closed') heardClosed(id, how, `${name} was stopped, so I checked again.`)
  else if (how === 'gone') heardClosed(id, how)
  else {
    pile.putBack(id)
    say(`I couldn't stop ${name}. Restarting your PC will close it.`)
  }
}

function whyNotClosed(name, how) {
  switch (how) {
    case 'background': {
      const inBackground = `${name} closed its window but is still running in the background.`
      return `${inBackground} ${Rules.words.background}`.trim()
    }
    case 'refused': return Rules.words.refused(name)
    case 'gone': return `${name} isn't open any more.`
    default: return `${name} is still open. It may be asking you to save something.`
  }
}

// ---- what the program around the page says

const heard = {
  front: message => setFront(message.on),
  beat: message => { if (state.phase === 'checking') heardBeat(message) },
  readings: message => { if (state.phase === 'checking') finish(message.readings) },
  closed: message => heardClosed(message.id, message.how),
  forced: message => heardForced(message.id, message.how),
  said: message => say(message.text),
  icons: message => {
    for (const id in message.icons) {
      Draw.addIcon(id, message.icons[id]).then(() => { if (isAwake()) paint() })
    }
  },
}
if (native) {
  native.addEventListener('message', event => {
    const { kind } = event.data
    if (Object.hasOwn(heard, kind)) heard[kind](event.data)
  })
}

// ---- the keyboard

const MOVES_FOCUS = ['Tab', 'ArrowDown', 'ArrowUp', 'Enter', ' ']

// The ring around the chosen button only shows once the keyboard is used.
addEventListener('pointerdown', () => body.classList.remove('keys'), true)
addEventListener('keydown', event => {
  if (MOVES_FOCUS.includes(event.key)) body.classList.add('keys')

  const isAsking = $('dialog[open]')
  if (event.key === 'F5' || (event.ctrlKey && event.key === 'r')) {
    event.preventDefault()
    if (!isAsking) check()
  }
  const isPlainCtrl = event.ctrlKey && !event.altKey && !event.shiftKey && !event.repeat
  if (isPlainCtrl && !isAsking) {
    const wanted = event.key.toLowerCase()
    const buttons = [...document.querySelectorAll('main > :not(.old) [data-key]')]
    const pressed = buttons.find(b => b.dataset.key.toLowerCase() === wanted)
    const isVisible = pressed && pressed.offsetParent
    if (isVisible) {
      event.preventDefault()
      pressed.click()
    }
  }
})

// ---- start

drawSky()
show()
describe()
paint()
nextBeat()
send({ do: 'hello', example: exampleName })
if (measuring && measuring !== 'asleep') check()
