// The window: what is on screen, the bunny's clock, and touch.
// It can only ask the Windows side for a few named things: check, close, open, icons, save.
'use strict'
const $ = (s, at = document) => at.querySelector(s), native = window.chrome && window.chrome.webview, send = m => native && native.postMessage(m)
const options = new URLSearchParams(location.search), exampleName = Rules.EXAMPLES.includes(options.get('example')) ? options.get('example') : native ? null : 'memory'
const measuring = options.get('measure'), calmWish = matchMedia('(prefers-reduced-motion: reduce)'), WIDE = 420
const words = $('#words'), stage = $('#stage'), body = document.body

// ---- the bunny and what is on its head

const bunny = new LoadedBunny({ mood: 'sleeping', calm: calmWish.matches }), pile = new Pile(), loads = new Map()
let rate = 10, last = 0, front = false, dragging = false, timer = 0, frameAsked = 0, phase = 'ready', answer = null, machine = '', owedJump = false
const stageSize = () => [WIDE, innerHeight], scale = () => Math.min(WIDE / 545, innerHeight / 815), floor = () => [WIDE * .485, innerHeight * .885]
const units = (x, y) => { const k = scale(), f = floor(); return [(x - f[0]) / k, (y - f[1]) / k] }

// Hundreds of short pencil strokes are far slower on the graphics chip than on the processor. This asks for the processor.
const pen = canvas => canvas.getContext('2d', { willReadFrequently: true })
function size() {
  const w = dragging || pile.items.some(i => ['held', 'aside', 'leaving'].includes(i.phase)) ? innerWidth : Math.min(innerWidth, WIDE + 90), k = Math.min(devicePixelRatio, 2)
  if (stage.width !== Math.round(w * k) || stage.height !== Math.round(innerHeight * k)) { stage.width = Math.round(w * k); stage.height = Math.round(innerHeight * k); stage.style.width = w + 'px'; stage.style.height = innerHeight + 'px' }
  return k
}
function paint() {
  const k = size(), c = pen(stage), s = scale(), f = floor()
  c.setTransform(k, 0, 0, k, 0, 0); c.clearRect(0, 0, stage.width, stage.height); c.translate(f[0], f[1]); c.scale(s, s)
  bunny.draw(c, Draw.LOOK); Draw.pile(c, pile, loads, bunny.calm ? 0 : Math.floor(bunny.t * 7))
}
let awake = () => !!measuring || (front && !document.hidden)
function beat(now) {
  frameAsked = 0
  if (!awake()) { last = 0; return }
  if (measuring === 'busy' && !bunny.action) bunny.play(['binky', 'hop', 'boop', 'look'][Math.floor(Math.random() * 4)])
  const gap = now - last
  if (!last || gap >= 1000 / rate - 4) {
    const dt = last ? Math.min(gap / 1000, .1) : 0
    last = now
    for (let left = dt; left > 0; left -= .05) { const h = Math.min(left, .05); bunny.step(h); pile.step(h, bunny) }
    rate = Math.max(bunny.picturesPerSecond, pile.picturesPerSecond)
    paint()
  }
  next()
}
// A plain timer while it only breathes: asking for every screen refresh would wake the PC for nothing.
function next() {
  clearTimeout(timer)
  if (frameAsked || !awake()) return
  if (rate <= 15) timer = setTimeout(() => { frameAsked = requestAnimationFrame(beat) }, 1000 / rate - 8); else frameAsked = requestAnimationFrame(beat)
}
const stir = () => { rate = Math.max(rate, 30); clearTimeout(timer); next() }

function setFront(on) {
  if (on === front) return
  front = on
  if (!awake()) { bunny.letGo(); if (taken) drop(true); return }
  last = 0
  if (owedJump && bunny.mood === 'healthy') bunny.play('binky')
  owedJump = false; stir()
}
document.addEventListener('visibilitychange', () => { last = 0; stir() })
if (!native) { front = document.hasFocus() || true }
addEventListener('resize', () => { drawSky(); size(); paint() })
calmWish.addEventListener('change', () => { bunny.calm = calmWish.matches; stir() })

function look(x, y) {
  const g = x === null ? null : [Math.max(-1, Math.min(1, x / 230)), Math.max(-1, Math.min(1, (y + 130) / 230))]
  if (String(g) === String(bunny.gaze)) return
  bunny.gaze = g; if (!g) bunny.lookAhead(); stir()
}
function describe() {
  const mood = bunny.mood === 'verySick' ? 'very sick' : bunny.mood, on = [...loads.values()].map(l => `${l.name}, ${l.amount}`)
  stage.setAttribute('aria-label', `A bunny, ${mood}` + (on.length ? '. On its head: ' + on.join('; ') : ''))
}

// ---- touch

let taken = null, grabbed = null
const thingAt = (x, y) => { const id = pile.hit(...units(x, y)); return id ? loads.get(id) : null }
const overStage = e => !e.target.closest('main > *, dialog, button')
addEventListener('pointerdown', e => {
  if (e.button || !overStage(e) || $('dialog[open]')) return
  const p = units(e.clientX, e.clientY), l = thingAt(e.clientX, e.clientY)
  if (l) { const i = pile.get(l.id); taken = { load: l, dx: i.x - p[0], dy: i.y - p[1], x: e.clientX, y: e.clientY, moved: false } }
  else if (Math.abs(p[0]) < 200 && p[1] > -400 && p[1] < 30) grabbed = { x: e.clientX, y: e.clientY, pulling: false }
  if (taken || grabbed) { body.setPointerCapture(e.pointerId); body.style.cursor = 'grabbing'; e.preventDefault() }
})
addEventListener('pointermove', e => {
  const p = units(e.clientX, e.clientY)
  if (phase !== 'checking') look(p[0], p[1])
  if (taken) {
    if (!taken.moved && Math.abs(e.clientX - taken.x) + Math.abs(e.clientY - taken.y) < 5) return
    if (!taken.moved) { taken.moved = dragging = true; stage.classList.add('front') }
    pile.hold(taken.load.id, p[0] + taken.dx, p[1] + taken.dy); stir()
  } else if (grabbed) {
    const k = scale(), dx = (e.clientX - grabbed.x) / k, dy = (e.clientY - grabbed.y) / k
    if (Math.abs(dx) + Math.abs(dy) > 8) grabbed.pulling = true
    if (grabbed.pulling) { bunny.pull(dx, dy); stir() }
  } else body.style.cursor = overStage(e) && thingAt(e.clientX, e.clientY) ? 'grab' : ''
})
function drop(cancelled) {
  const t = taken; taken = null; dragging = false; stage.classList.remove('front')
  if (t && t.moved) { const clear = pile.release(t.load.id); if (clear) { if (cancelled) pile.putBack(t.load.id); else { dragging = true; ask(t.load.fix, t.load.id) } } }
  stir()
}
const letGo = cancelled => { body.style.cursor = ''; if (taken) drop(cancelled); else if (grabbed) { if (grabbed.pulling) bunny.letGo(); else bunny.poke(); stir() } grabbed = null }
addEventListener('pointerup', () => letGo(false)); addEventListener('pointercancel', () => letGo(true))
document.documentElement.addEventListener('pointerleave', () => { if (phase !== 'checking' && !taken && !grabbed) look(null) })

// ---- asking first

let question = null
function ask(fix, thing) {
  question = { fix, thing }
  $('#ask h2').textContent = fix.title; $('#ask p').textContent = fix.explanation; $('#ask .main').textContent = fix.title
  $('#ask').showModal(); $('#ask .quiet').focus()
}
$('#ask').addEventListener('click', e => { if (e.target.value) $('#ask').close(e.target.value) })
$('#ask').addEventListener('close', () => {
  const q = question, yes = $('#ask').returnValue === 'yes'
  $('#ask').returnValue = ''; question = null; dragging = false
  if (!q) return
  if (yes && q.fix.action === 'close') close(q.fix)
  else { if (yes) send({ do: 'open', what: q.fix.action }); if (q.thing) pile.putBack(q.thing) }
  stir()
})
const nameOf = id => (loads.get(id) || {}).name || (answer && [answer.lead, ...answer.others].filter(Boolean).map(f => f.fix).find(f => f.id === id) || { title: '' }).title.replace('Close ', '') || 'The app'
const closedExamples = []
function close(fix) {
  const name = fix.title.replace('Close ', '')
  if (exampleName) { closedExamples.push(fix.id); return closed(fix.id, 'closed', `This is an example, so ${name} wasn't really closed.`) }
  say(`Asked ${name} to close…`); send({ do: 'close', id: fix.id })
}
// Whether closing it helped is something to measure, not to assume.
function closed(id, how, because) {
  const name = nameOf(id)
  if (how === 'closed') { pile.remove(id); if (!bunny.calm) bunny.poke(); say('Closed. Checking again…'); setTimeout(() => check(because || `${name} has closed, so I checked again.`), 1600) }
  else {
    pile.putBack(id)
    say(how === 'background' ? `${name} closed its window but is still running in the background. You may find it near the clock.` : how === 'refused' ? `Windows didn't let me ask ${name}. Try closing it yourself.` : how === 'gone' ? `${name} isn't open any more.` : `${name} is still open. It may be asking you to save something.`)
  }
  stir()
}
let note = ''
function say(s) { note = s; const n = $('.result:not(.old) .note'); if (n) { n.textContent = s; n.hidden = !s } }

// ---- a check

const live = { beats: [], last: 0, length: 6, disk: '', timer: 0 }
let reason = ''
function check(because = '') {
  if (phase === 'checking') return
  phase = 'checking'; reason = because; note = ''
  Object.assign(live, { beats: [], last: performance.now(), length: exampleName ? 3.6 : 6, disk: '' })
  for (const i of pile.items) pile.remove(i.id)
  bunny.setMood('healthy', bunny.calm || !awake(), false); bunny.onlyIdle = 'earFlick'; if (!bunny.calm) bunny.play('look')
  show(); if (!awake()) { pile.clear(); paint() } stir()
  if (exampleName) {
    const m = Rules.example(exampleName, closedExamples); let i = 0
    clearInterval(live.timer)
    live.timer = setInterval(() => { i++; const w = 1 + .25 * Math.sin(i * 1.9) + .18 * Math.sin(i * .83); reading({ busy: Math.min(1, m.cpu.busy * w), traffic: m.memory ? m.memory.trafficBytesPerSecond * w : null, freeBytes: i > 5 ? m.disk.freeBytes : null }); if (i >= 18) { clearInterval(live.timer); finish(m) } }, 200)
  } else send({ do: 'check' })
}
function reading(b) {
  live.beats.push(b); live.last = performance.now(); if (b.freeBytes) live.disk = `${Math.round(b.freeBytes / Rules.GiB)} GB of disk space free`
  const n = live.beats.length; look(300 + n * 12, -330 + 90 * Math.sin(n * .7))      // it watches the pencil draw
  const v = document.querySelectorAll('.live:not(.old) .line b')
  if (v.length) { v[0].textContent = b.busy === null ? '' : Math.round(b.busy * 100) + '% busy'; v[1].textContent = b.traffic === null ? "Couldn't read it" : Math.round(b.traffic / Rules.MiB) + ' MB a second'; $('.live:not(.old) .facts').textContent = live.disk }
}
async function finish(m) {
  answer = Rules.diagnose(m); phase = 'done'; note = reason
  machine = [m.machine && m.machine.chip, m.memory && Math.round(m.memory.totalBytes / Rules.GiB) + ' GB memory'].filter(Boolean).join(', ')
  loads.clear(); answer.pile.forEach(l => loads.set(l.id, l))
  for (const a of m.apps || []) if (a.icon) Draw.addIcon(a.id, a.icon)
  bunny.onlyIdle = null; bunny.gaze = null; bunny.lookAhead()
  const still = bunny.calm || !awake()
  if (answer.mood !== bunny.mood) bunny.setMood(answer.mood, still)
  pile.drop(answer.pile.map(l => ({ ...l, half: Pile.sizeOf(l, answer.lead && answer.lead.cause === 'diskFull') })), answer.mood === 'healthy' && !bunny.calm ? 2.1 : .3)
  if (bunny.calm) for (let i = 0; i < 480; i++) { bunny.step(1 / 60); pile.step(1 / 60, bunny) }
  if (answer.mood === 'healthy' && !bunny.calm) { if (awake()) bunny.play('binky'); else owedJump = true }
  show(); describe(); paint(); stir()
}
function drawLive() {
  const box = $('.live:not(.old)')
  if (!box || phase !== 'checking') return
  if (awake()) {
    const now = performance.now(), top = Math.max(20 * Rules.MiB, ...live.beats.map(b => b.traffic || 0)), part = bunny.calm ? 1 : (now - live.last) / 200
    box.querySelectorAll('canvas').forEach((v, i) => {
      const k = Math.min(devicePixelRatio, 2), w = v.clientWidth, h = v.clientHeight, c = pen(v)
      if (v.width !== Math.round(w * k)) { v.width = Math.round(w * k); v.height = Math.round(h * k) }
      c.setTransform(k, 0, 0, k, 0, 0); Draw.graph(c, w, h, live.beats.map(b => i ? (b.traffic || 0) / top : b.busy || 0), live.length / .2, part, bunny.calm ? 0 : now / 1000, 200 + i * 30)
    })
  }
  setTimeout(() => requestAnimationFrame(drawLive), 26)
}

// ---- the words

const el = (tag, cls, ...kids) => { const e = document.createElement(tag); if (cls) e.className = cls; e.append(...kids); return e }
const button = (text, cls, f) => { const b = el('button', cls, text); b.onclick = f; return b }
const list = a => a.map((s, i) => i && !s.startsWith('Windows') ? s[0].toLowerCase() + s.slice(1) : s).join(', ') + '.'
const SURENESS = { sure: "I'm sure this is slowing it down.", likely: 'This is probably the main reason.', maybe: "This could be the reason, but I'm not certain." }

function show() {
  const scene = phase === 'ready' ? 'night' : phase === 'checking' ? 'day' : Draw.sceneOf(answer)
  body.dataset.scene = scene; send({ do: 'scene', name: scene })
  for (const o of [...words.children]) if (o.classList.contains('old')) o.remove(); else { o.classList.add('old'); o.inert = true; setTimeout(() => o.remove(), 160) }
  words.scrollTop = 0
  words.append(phase === 'ready' ? start() : phase === 'checking' ? looking() : result(answer))
  if (phase === 'checking') drawLive(); else $('button', words.lastChild).focus({ preventScroll: true })
}
const start = () => el('section', 'start', el('h1', '', 'Why is my PC slow?'), el('p', '', "I'll watch it for a few seconds and tell you the main reason, in plain words."), button('Check my PC', 'main', () => check()), el('small', '', 'Nothing is changed, and nothing leaves this PC.'))
function looking() {
  const line = s => el('div', 'line', s, el('b', ''))
  return el('section', 'live', el('h1', '', reason ? 'Checking again…' : 'Looking around…'), line('Processor'), el('canvas'), line('Moving between memory and disk'), el('canvas'), el('div', 'facts'))
}
function result(d) {
  const s = el('section', 'result'), row = el('div', 'row')
  if (exampleName) s.append(el('p', 'tag', 'Example readings, not this PC'))
  s.append(el('h1', '', d.headline), el('div', 'why', ...(d.lead ? [...d.lead.evidence, SURENESS[d.lead.confidence]] : [d.detail]).map(t => el('p', '', t))))
  const f = d.lead && d.lead.fix
  if (f && f.action === 'advice') s.append(el('p', 'do', f.title))
  if (f && f.action !== 'advice') row.append(button(f.title + '…', 'main', () => ask(f, loads.has(f.id) ? f.id : null)), button('Check again', 'quiet', () => check()))
  else row.append(button('Check again', 'main', () => check()))
  row.append(button('Save as image…', 'quiet', share)); s.append(row)
  if (d.pile.some(l => l.kind === 'app')) s.append(el('p', 'hint', "On the bunny: what takes up most. Drag an app off to close it. I'll ask first."))
  const n = el('p', 'note', note); n.hidden = !note; n.setAttribute('role', 'status'); s.append(n)
  if (d.others.length) { const box = el('div', 'list'); d.others.forEach(o => box.append(row2(o))); s.append(el('h3', '', 'Also noticed'), box) }
  const foot = el('p', 'foot'); if (d.checkedAndFine.length) foot.append('Checked and fine: ' + list(d.checkedAndFine), el('br')); if (d.couldNotCheck.length) foot.append("Couldn't check: " + list(d.couldNotCheck)); s.append(foot)
  return s
}
function row2(f) {
  const more = el('div', 'more', ...f.evidence.map(t => el('p', '', t)), f.fix.action === 'advice' ? el('p', '', el('b', '', f.fix.title)) : button(f.fix.title + '…', 'quiet', () => ask(f.fix, null)))
  const head = button(f.title, '', () => { more.hidden = !more.hidden; head.setAttribute('aria-expanded', String(!more.hidden)) })
  head.append(el('span', '', f.impact)); head.setAttribute('aria-expanded', 'false'); more.hidden = true
  return el('div', '', head, more)
}

// ---- the card

const drawCard = () => Draw.card($('#card'), answer, machine, !!exampleName, $('#share input').checked)
function share() { drawCard(); $('#share').showModal() }
$('#share input').onchange = drawCard
$('#share').addEventListener('click', e => {
  if (e.target.value === 'no') $('#share').close()
  if (e.target.value === 'save') { send({ do: 'save', png: $('#card').toDataURL('image/png').split(',')[1] }); $('#share').close() }
})

// ---- the Windows side

if (native) native.addEventListener('message', e => {
  const m = e.data
  if (m.kind === 'front') setFront(m.on)
  if (m.kind === 'beat' && phase === 'checking') reading(m)
  if (m.kind === 'readings' && phase === 'checking') finish(m.readings)
  if (m.kind === 'closed') closed(m.id, m.how)
  if (m.kind === 'said') say(m.text)
  if (m.kind === 'icons') for (const id in m.icons) Draw.addIcon(id, m.icons[id]).then(() => { if (awake()) paint() })
})
function drawSky() { const v = $('#stars'), k = Math.min(devicePixelRatio, 2); v.width = innerWidth * k; v.height = innerHeight * k; const c = v.getContext('2d'); c.scale(k, k); Draw.night(c, innerWidth, innerHeight) }
addEventListener('pointerdown', () => body.classList.remove('keys'), true)
addEventListener('keydown', e => {
  if (['Tab', 'ArrowDown', 'ArrowUp', 'Enter', ' '].includes(e.key)) body.classList.add('keys')      // show where the keyboard is, once it is used
  if (e.key === 'F5' || (e.ctrlKey && e.key === 'r')) { e.preventDefault(); if (!$('dialog[open]')) check() } })
drawSky(); show(); describe(); paint(); next(); send({ do: 'hello', example: exampleName })
if (measuring && measuring !== 'asleep') check()
