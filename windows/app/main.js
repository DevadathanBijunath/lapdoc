// The window: what is on screen, the bunny's clock, and touch.
// It can only ask the program around it for a few named things: check, close, open, icons, save.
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
  bunny.draw(c, Draw.LOOK); Draw.pile(c, pile, loads, bunny.calm ? 0 : Math.floor(bunny.t * 7), true, true)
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
  $('#ask .main').hidden = fix.action === 'advice'; $('#ask .quiet').textContent = fix.action === 'advice' ? 'OK' : 'Not now'      // some apps can't be asked, only pointed at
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
    say(how === 'background' ? `${name} closed its window but is still running in the background. ${Rules.words.background}`.trim() : how === 'refused' ? Rules.words.refused(name) : how === 'gone' ? `${name} isn't open any more.` : `${name} is still open. It may be asking you to save something.`)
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
  return el('section', 'live', el('h1', '', reason ? 'Checking again…' : 'Looking around…'), line('Processor'), el('canvas'), line(Rules.words.moving), el('canvas'), el('div', 'facts'))
}
// One headline, one short reason, one button. Everything else opens on a click.
function result(d) {
  const a = Rules.answer(d), s = el('section', 'result'), f = a.fix, acts = f && f.action !== 'advice'
  if (exampleName) s.append(el('p', 'tag', 'Example readings, not this PC'))
  s.append(el('h1', '', a.headline), el('p', 'why', a.reason))
  if (a.doubt) s.append(el('p', 'doubt', a.doubt))
  if (f && !acts) s.append(el('p', 'do', f.title))
  s.append(el('div', 'row', key(acts ? button(f.title + '…', 'main', () => ask(f, loads.has(f.id) ? f.id : null)) : button('Check again', 'main', () => check()), 'Enter')))
  const n = el('p', 'note', note); n.hidden = !note; n.setAttribute('role', 'status'); s.append(n)
  if (a.more.length) {
    const rows = a.more.map((t, i) => topicRow(t, i < 9 ? String(i + 1) : '')), box = el('div', 'list', ...rows)
    const line = opener(a.more.length === 1 ? '1 more thing' : a.more.length + ' more things', 'more', box, 'e')
    if (rows.length === 1) line.addEventListener('click', () => { if (!box.hidden) rows[0].open(true) })      // one alone needs no second click
    s.append(line, box)
  }
  const small = details(a.details); small.append(el('div', 'part thanks', el('p', '', 'LapDoc is free.'), coffee()))
  const links = el('div', 'links', opener('Details', '', small, 'd', () => links))
  if (acts) links.append(button('Check again', 'link', () => check()))
  links.append(key(button('Save as image…', 'link', share), 's')); s.append(links, small)
  if (d.pile.some(l => l.fix.action === 'close')) s.append(el('p', 'hint', "Drag an app off to close it. I'll ask first."))
  return s
}
// Only here, and only on a click: never as a reminder. The browser opens it, not LapDoc.
function coffee() { const b = button('Buy me a coffee', 'link', () => send({ do: 'open', what: 'coffee' })); b.setAttribute('role', 'link'); b.title = 'Opens buymeacoffee.com in your browser'; return b }
const key = (b, k) => { if (k) { b.dataset.key = k; b.setAttribute('aria-keyshortcuts', 'Control+' + k.toUpperCase()); b.title = `Ctrl+${k.length > 1 ? k : k.toUpperCase()}` } return b }
const reveal = (e, block = 'nearest') => e.scrollIntoView({ block, behavior: calmWish.matches ? 'auto' : 'smooth' })
// A line of text that opens something below it.
function opener(text, cls, box, k, top) {
  const b = key(button(text, 'link opens ' + cls, () => { box.hidden = !box.hidden; b.setAttribute('aria-expanded', String(!box.hidden)); if (!box.hidden) top ? reveal(top(), 'start') : reveal(box) }), k)
  box.hidden = true; b.setAttribute('aria-expanded', 'false')
  return b
}
function topicRow(t, k) {
  const body = el('div', 'body', ...t.reasons.map(r => el('p', '', r)), ...t.fixes.map(f => f.action === 'advice' ? el('p', '', el('b', '', f.title)) : button(f.title + '…', 'inner', () => ask(f, loads.has(f.id) ? f.id : null))))
  const head = key(button(t.title, 'opens', () => row.open(body.hidden)), k), row = el('div', '', head, body)
  row.open = on => { if (on && row.parentNode) for (const r of row.parentNode.children) if (r !== row) r.open(false); body.hidden = !on; head.setAttribute('aria-expanded', String(on)); if (on) reveal(row) }
  body.hidden = true; head.setAttribute('aria-expanded', 'false')
  return row
}
function details(a) {
  const box = el('div', 'list details'), part = (title, ...kids) => box.append(el('div', 'part', el('h3', '', title), ...kids)), line = t => el('p', '', t)
  if (a.why.length || a.sureness) part('About this answer', ...(a.sureness ? [el('p', '', el('b', '', a.sureness))] : []), ...a.why.map(line))
  if (a.tips.length) part('Small things', el('div', 'rows', ...a.tips.map(t => topicRow(t, ''))))
  if (a.fine.length) part('Checked and fine', line(list(a.fine)))
  if (a.missing.length) part("Couldn't check", line(list(a.missing)))
  return box
}

// ---- the card

const drawCard = () => Draw.card($('#card'), answer, machine, !!exampleName, $('#share input').checked)
function share() { drawCard(); $('#share').showModal() }
$('#share input').onchange = drawCard
$('#share').addEventListener('click', e => {
  if (e.target.value === 'no') $('#share').close()
  if (e.target.value === 'save') { send({ do: 'save', png: $('#card').toDataURL('image/png').split(',')[1] }); $('#share').close() }
})

// ---- the program around the page, on Windows and Linux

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
  if (e.key === 'F5' || (e.ctrlKey && e.key === 'r')) { e.preventDefault(); if (!$('dialog[open]')) check() }
  if (e.ctrlKey && !e.altKey && !e.shiftKey && !e.repeat && !$('dialog[open]')) { const b = [...document.querySelectorAll('main > :not(.old) [data-key]')].find(b => b.dataset.key.toLowerCase() === e.key.toLowerCase()); if (b && b.offsetParent) { e.preventDefault(); b.click() } } })
drawSky(); show(); describe(); paint(); next(); send({ do: 'hello', example: exampleName })
if (measuring && measuring !== 'asleep') check()
