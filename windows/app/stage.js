// The bunny's side of the window: where it stands, when it is drawn, and the night sky behind it.
'use strict'

// The bunny's part of the window; the words have the rest. The same as --side in style.css.
const stageWidth = () => Math.max(300, Math.min(420, innerWidth * .42))
const SMOOTH = 1 / 60                // seconds between two steps when time is skipped

const bunny = new LoadedBunny({ mood: 'sleeping', calm: calmWish.matches })
const pile = new Pile()

// ---- places. The bunny counts in units of its own, from the point where it sits.

const scale = () => Math.min(stageWidth() / 545, innerHeight / 815)
const seat = () => [stageWidth() * .485, innerHeight * .885]
function toUnits(x, y) {
  const k = scale()
  const [seatX, seatY] = seat()
  return [(x - seatX) / k, (y - seatY) / k]
}

// Makes the canvas as big as it has to be, and no bigger. Returns its pixels per unit.
function fitStage() {
  const isAnyOff = pile.items.some(item => ['held', 'aside', 'leaving'].includes(item.phase))
  const width = state.isDragging || isAnyOff ? innerWidth : Math.min(innerWidth, stageWidth() + 90)
  const k = sharpness()
  const pixelsWide = Math.round(width * k)
  const pixelsHigh = Math.round(innerHeight * k)
  if (stage.width !== pixelsWide || stage.height !== pixelsHigh) {
    stage.width = pixelsWide
    stage.height = pixelsHigh
    stage.style.width = width + 'px'
    stage.style.height = innerHeight + 'px'
  }
  return k
}

function paint() {
  const k = fitStage()
  const c = penFor(stage)
  c.setTransform(k, 0, 0, k, 0, 0)
  c.clearRect(0, 0, stage.width, stage.height)
  c.translate(...seat())
  c.scale(scale(), scale())
  bunny.draw(c, Draw.LOOK)
  Draw.pile(c, pile, loads, bunny.calm ? 0 : Math.floor(bunny.t * 7), true, true)
}

// ---- the clock. Nothing is drawn while the window is in the back.

let rate = 10                // pictures a second
let lastBeat = 0             // when the last picture was drawn, or 0 after a pause
let timer = 0
let frameAsked = 0
let owedJump = false         // it wanted to jump for joy, but nobody was looking

const isAwake = () => !!measuring || (state.isFront && !document.hidden)

function moveAll(seconds) {
  bunny.step(seconds)
  pile.step(seconds, bunny)
}

function beat(now) {
  frameAsked = 0
  if (!isAwake()) {
    lastBeat = 0
    return
  }
  if (measuring === 'busy' && !bunny.action) {
    bunny.play(['binky', 'hop', 'boop', 'look'][Math.floor(Math.random() * 4)])
  }
  const gap = now - lastBeat
  if (!lastBeat || gap >= 1000 / rate - 4) {
    const dt = lastBeat ? Math.min(gap / 1000, .1) : 0
    lastBeat = now
    for (let left = dt; left > 0; left -= .05) moveAll(Math.min(left, .05))
    rate = Math.max(bunny.picturesPerSecond, pile.picturesPerSecond)
    paint()
  }
  nextBeat()
}

// A plain timer while it only breathes: asking for every screen refresh would wake the PC for nothing.
function nextBeat() {
  clearTimeout(timer)
  if (frameAsked || !isAwake()) return
  const askForFrame = () => { frameAsked = requestAnimationFrame(beat) }
  if (rate <= 15) timer = setTimeout(askForFrame, 1000 / rate - 8)
  else askForFrame()
}

// Something changed, so draw again soon.
function stir() {
  rate = Math.max(rate, 30)
  clearTimeout(timer)
  nextBeat()
}

function setFront(isFront) {
  if (isFront === state.isFront) return
  state.isFront = isFront
  if (!isAwake()) {
    bunny.letGo()
    if (taken) dropTaken(true)
    return
  }
  lastBeat = 0
  if (owedJump && bunny.mood === 'healthy') bunny.play('binky')
  owedJump = false
  stir()
}

document.addEventListener('visibilitychange', () => {
  lastBeat = 0
  stir()
})
addEventListener('resize', () => {
  drawSky()
  fitStage()
  paint()
})
calmWish.addEventListener('change', () => {
  bunny.calm = calmWish.matches
  stir()
})

// ---- where the bunny looks, and what a screen reader says about it

const withinOne = value => Math.max(-1, Math.min(1, value))

// Looks at a point in its own units, or straight ahead for null.
function look(x, y) {
  const gaze = x === null ? null : [withinOne(x / 230), withinOne((y + 130) / 230)]
  if (String(gaze) === String(bunny.gaze)) return
  bunny.gaze = gaze
  if (!gaze) bunny.lookAhead()
  stir()
}

function describe() {
  const mood = bunny.mood === 'verySick' ? 'very sick' : bunny.mood
  const things = [...loads.values()].map(load => `${load.name}, ${load.amount}`)
  const onHead = things.length ? '. On its head: ' + things.join('; ') : ''
  stage.setAttribute('aria-label', `A bunny, ${mood}` + onHead)
}

// ---- the sky

function drawSky() {
  const canvas = $('#stars')
  const k = sharpness()
  canvas.width = innerWidth * k
  canvas.height = innerHeight * k
  const c = canvas.getContext('2d')
  c.scale(k, k)
  Draw.night(c, innerWidth, innerHeight)
}
