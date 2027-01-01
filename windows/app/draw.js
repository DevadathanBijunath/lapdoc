// Everything drawn except the bunny itself: the things on its head, their names, the sky and the live graphs.
// The picture people can save is in card.js.
//
// It all uses one blue pencil, the same one the bunny is drawn with. `frame` counts up a few times a second
// and makes the pencil lines wobble.
(function (root) {
'use strict'

const { clamp, noise, smooth, ribbon } = BUNNY_TOOLS
const LINE = '#2B3C78'
const INK = '#1E2B5C'
const CARAMEL = '#F2A33C'
const PINK = '#F58E84'
const ICE = '#86C5DD'
const WHITE = '#fff'
const FULL_TURN = 7                  // a little more than 2π, enough to close any circle
const WOBBLES = 4                    // different wobbles of a line, shown one after another

const TITLE_FONT = '"Segoe UI Variable Display", "Segoe UI", system-ui'
const TEXT_FONT = '"Segoe UI Variable Text", "Segoe UI", system-ui'

const LOOK = { ...BUNNY_LOOKS.print, floor: 'rgba(30,43,92,.14)' }
const SCENES = {      // [sky, ground]
  night: ['#24326c', '#1b2758'],
  day: ['#bbd8f4', '#9cc5ea'],
  fever: ['#f9cfc0', '#f2b09f'],
  fog: ['#d5dbea', '#bec8de'],
}
const sceneOf = d => d.verdict === 'problem' ? 'fever' : d.verdict === 'healthy' ? 'day' : 'fog'

// ---- the pencil

// Two passes that wobble a little, like the bunny's own outline.
//   w: line width. closed: joined at the ends. col: colour. boil: how much it wobbles.
function pencil(c, points, seed, { w = 3.6, closed = false, frame = 0, col = LINE, boil = 2.1 } = {}) {
  const path = closed ? points.concat([points[0], points[1]]) : points
  const shift = frame % WOBBLES * 9
  for (let pass = 0; pass < 2; pass++) {
    const passSeed = seed + pass * 13
    const wobbly = path.map(([x, y], i) => [
      x + noise(i * .23, passSeed + shift) * boil,
      y + noise(i * .23, passSeed + 40 + shift) * boil,
    ])
    const width = i => {
      const fromEnd = Math.min(i, path.length - i)
      const taper = closed ? 1 : Math.min(1, fromEnd / (path.length * .22) + .35)      // thin at both ends
      return Math.max(.8, w * taper * (.8 + .5 * noise(i * .3, seed + pass)))
    }
    ribbon(c, wobbly, width, col)
  }
}

function drawPolygon(c, points) {
  c.beginPath()
  for (const [x, y] of points) c.lineTo(x, y)
  c.closePath()
}

// ---- stickers: one for every thing on the bunny's head. `h` is half a side.

const icons = new Map()       // id -> picture, or null when there is none

function addIcon(id, url) {
  if (icons.get(id)) return Promise.resolve()
  icons.set(id, null)
  if (!url) return Promise.resolve()
  const image = new Image()
  image.src = url
  const loaded = () => {
    icons.set(id, image)
    baked.clear()
  }
  return image.decode().then(loaded, () => {})      // a broken picture is the same as none
}

function square(c, h) {
  c.beginPath()
  c.roundRect(-h, -h, h * 2, h * 2, h * .46)
}

// The square's outline as points, for the pencil.
function edge(h) {
  const k = h * .8
  const m = h * .985
  return smooth([
    [-k * .6, -m], [k * .6, -m], [k, -k * 1.1],
    [m, -k * .6], [m, k * .6], [k, k * 1.1],
    [k * .6, m], [-k * .6, m], [-k, k * 1.1],
    [-m, k * .6], [-m, -k * .6], [-k, -k * 1.1],
  ], true, 5)
}

function sticker(c, load, h, frame, seed) {
  c.save()      // its shadow
  c.translate(5, 5)
  square(c, h)
  c.fillStyle = 'rgba(43,60,120,.22)'
  c.fill()
  c.restore()

  const line = (points, lineSeed, w) => pencil(c, smooth(points, false, 7), lineSeed, { w, frame })
  square(c, h)
  if (load.kind === 'app') drawApp(c, load, h)
  else if (load.kind === 'disk') drawDrawer(c, h, line)
  else drawBox(c, h, line)
  pencil(c, edge(h), seed, { closed: true, frame })
}

// An app shows its own icon, or its first letter.
function drawApp(c, load, h) {
  c.fillStyle = WHITE
  c.fill()
  const icon = icons.get(load.id)
  if (icon) {
    const side = h * 1.52
    c.imageSmoothingQuality = 'high'
    c.drawImage(icon, -side / 2, -side / 2, side, side)
    return
  }
  c.fillStyle = LINE
  c.font = `700 ${h * 1.05}px ${TITLE_FONT}`
  c.textAlign = 'center'
  c.textBaseline = 'middle'
  c.fillText(load.name.trim()[0] || '?', 0, h * .06)
}

// A full disk is a drawer so full that paper sticks out.
function drawDrawer(c, h, line) {
  c.fillStyle = ICE
  c.fill()
  for (const [x, turn] of [[-.45, -.1], [.02, .06], [.42, .14]]) {
    const a = h * .24
    const b = h * .4
    c.save()
    c.translate(h * x, -h * .42)
    c.rotate(turn)
    c.fillStyle = WHITE
    c.fillRect(-a, -b, a * 2, b * 2)
    line([[-a, b], [-a, -b]], 171, 2.2)
    line([[-a, -b], [a, -b]], 172, 2.2)
    line([[a, -b], [a, b]], 173, 2.2)
    c.restore()
  }
  c.save()      // the front of the drawer hides the lower half of the paper
  square(c, h)
  c.clip()
  c.fillStyle = ICE
  c.fillRect(-h, -h * .05, h * 2, h * 1.1)
  c.restore()
  line([[-h * .97, -h * .05], [0, -h * .02], [h * .97, -h * .05]], 174, 3)
  line([[-h * .25, h * .42], [0, h * .5], [h * .25, h * .42]], 175, 3)
}

// A program without a window comes in a cardboard box, with tape and a ">_" on it.
function drawBox(c, h, line) {
  c.fillStyle = CARAMEL
  c.fill()
  c.fillStyle = 'rgba(255,255,255,.75)'
  c.fillRect(-h * .16, -h, h * .32, h * .8)
  line([[-h * .95, -h * .28], [0, -h * .24], [h * .95, -h * .29]], 160, 2.6)
  line([[-h * .6, h * .35], [-h * .42, h * .5], [-h * .6, h * .65]], 161, 2.6)
  line([[-h * .28, h * .66], [h * .1, h * .65]], 162, 2.6)
}

// ---- drawing once, then only moving it

// Pencil lines are slow to draw.
// So each sticker and label is drawn once onto a canvas of its own and kept here.
const baked = new Map()
const MOST_BAKED = 80

// Returns [canvas, width, height]. `draw` only runs when there is no canvas for `name` at this size yet.
function once(c, name, w, h, draw) {
  const { a, b } = c.getTransform()
  const scale = Math.min(4, Math.hypot(a, b))
  const key = name + scale.toFixed(3)
  let canvas = baked.get(key)
  if (!canvas) {
    if (baked.size > MOST_BAKED) baked.clear()
    canvas = document.createElement('canvas')
    canvas.width = Math.ceil(w * scale)
    canvas.height = Math.ceil(h * scale)
    const own = canvas.getContext('2d', { willReadFrequently: true })
    own.scale(scale, scale)
    draw(own)
    baked.set(key, canvas)
  }
  return [canvas, canvas.width / scale, canvas.height / scale]
}

function stamp(c, load, h, frame, seed) {
  const side = Math.ceil(h * 2 + 34)
  const name = ['sticker', load.id, h, frame % WOBBLES].join()
  const [canvas, width, height] = once(c, name, side, side, own => {
    own.translate(side / 2, side / 2)
    sticker(own, load, h, frame, seed)
  })
  c.drawImage(canvas, -side / 2, -side / 2, width, height)
}

// Letters stay sharp only on whole pixels.
function drawSharp(c, [canvas, width, height], x, y) {
  const m = c.getTransform()
  const whole = (at, start) => Math.round(at * m.a + start) / m.a - start / m.a
  c.drawImage(canvas, whole(x, m.e), whole(y, m.f), width, height)
}

// ---- names next to the stickers

const NAME_FONT = '600 16.5px ' + TEXT_FONT
const AMOUNT_FONT = '400 15px ' + TEXT_FONT
const LABEL_WIDTH = 190
const LONGEST_NAME = 17              // letters that fit on one line

// `whole` gives a long name more lines instead of shortening it.
function label(c, load, x, y, whole) {
  const isLong = load.name.length > LONGEST_NAME
  if (whole && isLong) return tallLabel(c, load, x, y)
  const name = isLong ? load.name.slice(0, LONGEST_NAME - 1) + '…' : load.name
  const picture = once(c, ['label', name, load.amount].join(), LABEL_WIDTH, 48, own => {
    own.fillStyle = INK
    own.font = NAME_FONT
    own.fillText(name, 0, 18)
    drawAmount(own, load.amount, 37)
  })
  drawSharp(c, picture, x, y - 21)
}

function tallLabel(c, load, x, y) {
  c.save()
  c.font = NAME_FONT
  const lines = wrap(c, load.name, 152)
  c.restore()
  const height = lines.length * 20 + 28
  const picture = once(c, ['tall', load.name, load.amount].join(), LABEL_WIDTH, height, own => {
    own.fillStyle = INK
    own.font = NAME_FONT
    lines.forEach((text, i) => own.fillText(text, 0, 18 + i * 20, 188))
    drawAmount(own, load.amount, 17 + lines.length * 20)
  })
  drawSharp(c, picture, x, y - height / 2 + 3)
}

function drawAmount(c, amount, y) {
  c.font = AMOUNT_FONT
  c.globalAlpha = .85
  c.fillText(amount, 0, y)
}

// Splits text into lines no wider than `width` in the font that is set.
function wrap(c, text, width) {
  const lines = ['']
  for (const word of text.split(' ')) {
    const last = lines[lines.length - 1]
    const longer = last ? last + ' ' + word : word
    if (last && c.measureText(longer).width > width) lines.push(word)
    else lines[lines.length - 1] = longer
  }
  return lines
}

// ---- the whole pile

// Any number will do, as long as the same thing always gets the same one: its outline then keeps its shape.
const seedOf = id => 110 + [...id].reduce((sum, letter) => (sum * 31 + letter.charCodeAt(0)) % 97, 7)

// `loads` maps the ids in the pile to what the diagnosis says about them.
function pile(c, p, loads, frame, named = true, whole = false) {
  // What is in the hand goes in front of the rest.
  const inFront = item => item.phase === 'stacked' ? 0 : 1
  const ordered = p.items
    .map((item, n) => ({ item, isBottom: n === 0 }))
    .sort((a, b) => inFront(a.item) - inFront(b.item))

  for (const { item, isBottom } of ordered) {
    const load = loads.get(item.id)
    if (!load || item.phase === 'waiting') continue
    c.globalAlpha = Pile.alpha(item)
    if (named && item.landed && item.phase === 'stacked') {
      const raised = isBottom ? item.half * .3 : 0      // clear of the ears
      label(c, load, item.x + item.half * 1.08 + 12, item.y - raised, whole)
    }
    c.save()
    c.translate(item.x, item.y)
    c.rotate(item.angle)
    stamp(c, load, item.half, frame, seedOf(load.id))
    c.restore()
    c.globalAlpha = 1
  }
}

// ---- the night sky

const STARS = [      // [x, y, size], where x and y are shares of the window
  [.06, .16, 5], [.15, .34, 3], [.24, .12, 4], [.36, .27, 6], [.47, .09, 3], [.58, .2, 4],
  [.69, .1, 5], [.965, .3, 4], [.78, .13, 3], [.9, .72, 3], [.41, .49, 3], [.05, .53, 4],
]

function night(c, w, h) {
  STARS.forEach(([shareX, shareY, size], i) => {
    const x = shareX * w
    const y = shareY * h
    for (const turn of [.2, .2 + Math.PI / 2]) {      // two crossed lines
      const dx = Math.cos(turn) * size
      const dy = Math.sin(turn) * size
      const line = smooth([[x - dx, y - dy], [x, y], [x + dx, y + dy]], false, 4)
      pencil(c, line, 90 + i, { w: 2.2, col: 'rgba(255,255,255,.75)', boil: 1 })
    }
  })

  // A moon with a bite out of it: the clip leaves out the bite.
  const x = w * .87
  const y = h * .17
  c.save()
  c.beginPath()
  c.rect(0, 0, w, h)
  c.ellipse(x - 19, y - 11, 31, 31, 0, 0, FULL_TURN)
  c.clip('evenodd')
  c.fillStyle = CARAMEL
  c.beginPath()
  c.ellipse(x, y, 34, 34, 0, 0, FULL_TURN)
  c.fill()
  c.restore()
}

// ---- the live graphs

// The pencil draws the readings as they come in, one reading behind so that it can move smoothly.
//   values: the readings so far, from 0 to 1. total: how many there will be.
//   part: how far the pencil is on its way to the newest one. clock: seconds, for the wobble.
function graph(c, w, h, values, total, part, clock, seed) {
  const low = h - 6
  const high = 58
  const step = (w - 34) / total
  c.clearRect(0, 0, w, h)
  drawGroundLine(c, w, low + 4)
  if (values.length < 2) return

  const points = values.map((v, i) => [i * step + 2, low - clamp(v, 0, 1) * (low - high)])
  const last = points.length - 1
  const [fromX, fromY] = points[last - 1]
  const [toX, toY] = points[last]
  const k = clamp(part, 0, 1)
  const tip = [fromX + (toX - fromX) * k, fromY + (toY - fromY) * k]
  points[last] = tip

  const curve = smooth(points, false, 5)
  c.fillStyle = 'rgba(255,255,255,.55)'
  c.beginPath()
  c.moveTo(4, low + 4)
  for (const [x, y] of curve) c.lineTo(x + 4, y + 3)
  c.lineTo(tip[0] + 4, low + 4)
  c.fill()
  pencil(c, curve, seed, { w: 4, frame: Math.floor(clock * 7) })
  drawPencil(c, tip, clock)
}

function drawGroundLine(c, w, y) {
  c.strokeStyle = 'rgba(30,43,92,.3)'
  c.lineWidth = 1.5
  c.lineCap = 'round'
  c.setLineDash([1, 6])
  c.beginPath()
  c.moveTo(0, y)
  c.lineTo(w, y)
  c.stroke()
  c.setLineDash([])
}

// The pencil itself, standing on its tip.
function drawPencil(c, [x, y], clock) {
  const shape = (points, col) => {
    c.fillStyle = col
    drawPolygon(c, points)
    c.fill()
  }
  c.save()
  c.translate(x, y)
  c.rotate(.62 + Math.sin(clock * 23) * .05)
  shape([[0, 0], [-5, -13], [5, -13]], WHITE)
  shape([[0, 0], [-2, -5], [2, -5]], LINE)
  shape([[-5, -13], [5, -13], [5, -42], [-5, -42]], CARAMEL)
  shape([[-5, -42], [5, -42], [5, -49], [-5, -49]], PINK)
  c.strokeStyle = LINE
  c.lineWidth = 1.8
  c.lineJoin = 'round'
  drawPolygon(c, [[0, 0], [-5, -13], [-5, -49], [5, -49], [5, -13]])
  c.stroke()
  c.restore()
}

root.Draw = { LOOK, SCENES, INK, TITLE_FONT, sceneOf, wrap, addIcon, pile, night, graph }
})(window)
