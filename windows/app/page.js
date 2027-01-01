// The words side of the window: the start, the live graphs, and the answer.
// show() puts the right one on screen. What they say comes from answer.js.
'use strict'

// ---- small pieces

function el(tag, className, ...children) {
  const element = document.createElement(tag)
  if (className) element.className = className
  element.append(...children)
  return element
}
const paragraph = text => el('p', '', text)
const bold = text => el('p', '', el('b', '', text))

function button(text, className, onClick) {
  const element = el('button', className, text)
  element.onclick = onClick
  return element
}

// Lets Ctrl and a key press the button too. The keyboard part of main.js finds it by data-key.
function withKey(element, key) {
  if (!key) return element
  element.dataset.key = key
  element.setAttribute('aria-keyshortcuts', 'Control+' + key.toUpperCase())
  element.title = `Ctrl+${key.length > 1 ? key : key.toUpperCase()}`
  return element
}

function reveal(element, block = 'nearest') {
  element.scrollIntoView({ block, behavior: calmWish.matches ? 'auto' : 'smooth' })
}

// ["Memory", "Disk space"] becomes "Memory, disk space."
function sentenceOf(parts) {
  const inSentence = (part, i) =>
    i && !part.startsWith('Windows') ? part[0].toLowerCase() + part.slice(1) : part
  return parts.map(inSentence).join(', ') + '.'
}

// ---- what is on screen

const FADE_MS = 160

function show() {
  const { phase, answer } = state
  const scene = phase === 'ready' ? 'night' : phase === 'checking' ? 'day' : Draw.sceneOf(answer)
  body.dataset.scene = scene
  send({ do: 'scene', name: scene })

  for (const element of [...words.children]) {      // the old words fade out behind the new ones
    if (element.classList.contains('old')) {
      element.remove()
      continue
    }
    element.classList.add('old')
    element.inert = true
    setTimeout(() => element.remove(), FADE_MS)
  }
  words.scrollTop = 0
  words.append(phase === 'ready' ? startPage() : phase === 'checking' ? livePage() : resultPage(answer))
  if (phase === 'checking') drawLive()
  else $('button', words.lastChild).focus({ preventScroll: true })
}

function startPage() {
  return el('section', 'start',
    el('h1', '', 'Why is my PC slow?'),
    paragraph("I'll watch it for a few seconds and tell you the main reason, in plain words."),
    button('Check my PC', 'main', () => check()),
    el('small', '', 'Nothing is changed, and nothing leaves this PC.'))
}

// ---- while it is checking

function livePage() {
  const line = title => el('div', 'line', title, el('b', ''))
  return el('section', 'live',
    el('h1', '', state.reason ? 'Checking again…' : 'Looking around…'),
    line('Processor'), el('canvas'),
    line(Rules.words.moving), el('canvas'),
    el('div', 'facts'))
}

function showLiveNumbers({ busy, traffic }) {
  const [processor, moving] = document.querySelectorAll('.live:not(.old) .line b')
  if (!processor) return
  processor.textContent = busy === null ? '' : Math.round(busy * 100) + '% busy'
  moving.textContent = traffic === null
    ? "Couldn't read it"
    : Math.round(traffic / Rules.MiB) + ' MB a second'
  $('.live:not(.old) .facts').textContent = live.disk
}

function drawLive() {
  const box = $('.live:not(.old)')
  if (!box || state.phase !== 'checking') return
  if (isAwake()) {
    const now = performance.now()
    const part = bunny.calm ? 1 : (now - live.last) / BEAT_MS
    const clock = bunny.calm ? 0 : now / 1000
    const total = live.length / (BEAT_MS / 1000)
    const mostTraffic = Math.max(20 * Rules.MiB, ...live.beats.map(b => b.traffic || 0))
    const values = [
      live.beats.map(b => b.busy || 0),
      live.beats.map(b => (b.traffic || 0) / mostTraffic),
    ]
    box.querySelectorAll('canvas').forEach((canvas, i) => {
      const k = sharpness()
      const { clientWidth: width, clientHeight: height } = canvas
      if (canvas.width !== Math.round(width * k)) {
        canvas.width = Math.round(width * k)
        canvas.height = Math.round(height * k)
      }
      const c = penFor(canvas)
      c.setTransform(k, 0, 0, k, 0, 0)
      Draw.graph(c, width, height, values[i], total, part, clock, 200 + i * 30)
    })
  }
  setTimeout(() => requestAnimationFrame(drawLive), 26)      // about 25 pictures a second
}

// ---- the answer: one headline, one short reason, one button. Everything else opens on a click.

function resultPage(d) {
  const a = Rules.answer(d)
  const { fix } = a
  const canAct = fix && fix.action !== 'advice'
  const checkAgain = className => button('Check again', className, () => check())
  const page = el('section', 'result')

  if (exampleName) page.append(el('p', 'tag', 'Example readings, not this PC'))
  page.append(el('h1', '', a.headline), el('p', 'why', a.reason))
  if (a.doubt) page.append(el('p', 'doubt', a.doubt))
  if (fix && !canAct) page.append(el('p', 'do', fix.title))
  const main = canAct ? fixButton(fix, 'main') : checkAgain('main')
  page.append(el('div', 'row', withKey(main, 'Enter')))
  page.append(noteLine(), forceButton())
  if (a.more.length) page.append(...moreThings(a.more))

  const small = detailsBox(a.details)
  small.append(el('div', 'part thanks', paragraph('LapDoc is free.'), coffeeButton()))
  const links = el('div', 'links', opener('Details', '', small, 'd', () => links))
  if (canAct) links.append(checkAgain('link'))
  links.append(withKey(button('Save as image…', 'link', share), 's'))
  page.append(links, small)

  if (d.pile.some(load => load.fix.action === 'close')) {
    page.append(el('p', 'hint', "Drag an app off to close it. I'll ask first."))
  }
  return page
}

// The dots say that it asks first.
function fixButton(fix, className) {
  return button(fix.title + '…', className, () => askFirst(fix, loads.has(fix.id) ? fix.id : null))
}

// The small line under the main button. A screen reader reads it out when it changes.
function noteLine() {
  const line = el('p', 'note', state.note)
  line.hidden = !state.note
  line.setAttribute('role', 'status')
  return line
}

// Under that line, and only while an app that was asked to close is still open.
function forceButton() {
  const { stuck } = state
  const text = stuck ? `Force quit ${nameOf(stuck)}…` : ''
  const element = button(text, 'inner force', () => askToForce(state.stuck))
  element.hidden = !stuck
  return element
}

// `stuck` is the id of the app it is about, when that may be forced to quit.
function say(text, stuck = null) {
  state.note = text
  state.stuck = stuck
  const page = $('.result:not(.old)')
  if (!page) return
  const line = $('.note', page)
  line.textContent = text
  line.hidden = !text
  const old = $('.force', page)
  const hadFocus = old === document.activeElement
  old.replaceWith(forceButton())
  if (hadFocus) $('.main', page).focus({ preventScroll: true })
}

// The other problems, behind one line.
function moreThings(topics) {
  const rows = topics.map((topic, i) => topicRow(topic, i < 9 ? String(i + 1) : ''))
  const box = el('div', 'list', ...rows)
  const title = topics.length === 1 ? '1 more thing' : topics.length + ' more things'
  const line = opener(title, 'more', box, 'e')
  if (rows.length === 1) {      // one alone needs no second click
    line.addEventListener('click', () => {
      if (!box.hidden) rows[0].open(true)
    })
  }
  return [line, box]
}

// A line of text that opens `box` below it. `topOf` gives what should then be at the top of the window.
function opener(text, className, box, key, topOf) {
  const line = button(text, 'link opens ' + className, () => {
    box.hidden = !box.hidden
    line.setAttribute('aria-expanded', String(!box.hidden))
    if (box.hidden) return
    if (topOf) reveal(topOf(), 'start')
    else reveal(box)
  })
  withKey(line, key)
  box.hidden = true
  line.setAttribute('aria-expanded', 'false')
  return line
}

// One topic in a list. Opening it closes the others.
function topicRow(topic, key) {
  const fixes = topic.fixes.map(fix => fix.action === 'advice' ? bold(fix.title) : fixButton(fix, 'inner'))
  const inside = el('div', 'body', ...topic.reasons.map(paragraph), ...fixes)
  const head = withKey(button(topic.title, 'opens', () => row.open(inside.hidden)), key)
  const row = el('div', '', head, inside)
  row.open = isOpen => {
    if (isOpen && row.parentNode) {
      for (const other of row.parentNode.children) {
        if (other !== row) other.open(false)
      }
    }
    inside.hidden = !isOpen
    head.setAttribute('aria-expanded', String(isOpen))
    if (isOpen) reveal(row)
  }
  inside.hidden = true
  head.setAttribute('aria-expanded', 'false')
  return row
}

function detailsBox({ why, sureness, tips, fine, missing }) {
  const box = el('div', 'list details')
  const addPart = (title, ...children) => box.append(el('div', 'part', el('h3', '', title), ...children))
  if (why.length || sureness) {
    const first = sureness ? [bold(sureness)] : []
    addPart('About this answer', ...first, ...why.map(paragraph))
  }
  if (tips.length) addPart('Small things', el('div', 'rows', ...tips.map(tip => topicRow(tip, ''))))
  if (fine.length) addPart('Checked and fine', paragraph(sentenceOf(fine)))
  if (missing.length) addPart("Couldn't check", paragraph(sentenceOf(missing)))
  return box
}

// Only here, and only on a click: never as a reminder. The browser opens it, not LapDoc.
function coffeeButton() {
  const link = button('Buy me a coffee', 'link', () => send({ do: 'open', what: 'coffee' }))
  link.setAttribute('role', 'link')
  link.title = 'Opens buymeacoffee.com in your browser'
  return link
}

// ---- saving the answer as a picture

const shareBox = $('#share')
const showAppsBox = $('#share input')

function drawCard() {
  Draw.card($('#card'), state.answer, state.machine, !!exampleName, showAppsBox.checked)
}
function share() {
  drawCard()
  shareBox.showModal()
}
showAppsBox.onchange = drawCard
shareBox.addEventListener('click', event => {
  const choice = event.target.value
  if (choice === 'no') shareBox.close()
  if (choice === 'save') {
    const [, png] = $('#card').toDataURL('image/png').split(',')
    send({ do: 'save', png })
    shareBox.close()
  }
})
