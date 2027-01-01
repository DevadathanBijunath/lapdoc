// The bunny: how it moves and how it is drawn. Nothing else is needed to run this file.
//
// How to read it, from top to bottom:
//   1. LOOKS, MOODS, SPRINGS: the numbers that decide how it looks and feels
//   2. smooth() and ribbon(): turn a few points into a soft, hand-drawn line
//   3. class Bunny: step() moves it a little, draw() draws it
//   4. ACTIONS: the movements, such as a hop or a sneeze
//
// Units: the bunny is about 300 wide and 250 tall. (0, 0) is the middle of the floor under it.
// Up is negative. Angles are in radians.
//
// It uses only maths and simple shapes, so it can be ported to other drawing systems.
(function (root) {
'use strict'

const PI = Math.PI
const clamp = (value, low, high) => Math.min(high, Math.max(low, value))
const mix = (a, b, share) => a + (b - a) * share

// The same number in gives the same "random" number out, from 0 to 1.
const hash = n => {
  const s = Math.sin(n * 127.1 + 11.7) * 43758.5453
  return s - Math.floor(s)
}

// Smooth randomness from -1 to 1. It makes the pencil lines wobble.
const noise = (x, seed) => {
  const whole = Math.floor(x)
  const part = x - whole
  const eased = part * part * (3 - 2 * part)
  return mix(hash(whole + seed * 57), hash(whole + 1 + seed * 57), eased) * 2 - 1
}

// ---- 1. the numbers

// w: line width (0 means no outline). boil: how much the line wobbles.
// passes: how many times the line is drawn over.
// shift: how far a colour sits beside its outline, like a badly lined up print.
const LOOKS = {
  ink: {
    name: 'Brush', bg: '#CBDDD3', fur: '#FFFEFA', ear2: '#C88746', pink: '#EDA79C', line: '#29222B',
    shade: '#EFE7DA', cloth: '#D9584A', ice: '#7FB4CE', floor: '#B4CBBF',
    w: 7.5, boil: 1.5, shift: 0, passes: 1,
  },
  paper: {
    name: 'Paper', bg: '#2E6656', fur: '#FBF6EA', ear2: '#D98E3F', pink: '#F0A69B', line: '#1F2B2A',
    shade: '#E6DCC8', cloth: '#E8604C', ice: '#8FC6DA', floor: '#265749',
    w: 0, boil: 0, shift: 0, passes: 0,
  },
  print: {
    name: 'Pencil', bg: '#F3EFE6', fur: '#FFFFFF', ear2: '#F2A33C', pink: '#F58E84', line: '#2B3C78',
    shade: '#D9E3EE', cloth: '#F0614F', ice: '#86C5DD', floor: '#DAD8D6',
    w: 3.6, boil: 2.1, shift: 7, passes: 2,
  },
}

// How it rests in each mood.
//   sy: height (1 is normal)
//   ear: angle of the left and right ear (0 is straight up, more falls outwards)
//   bend: how much each ear curls
//   melt: how flat it sinks
//   lid: how far the eyes are closed (1 is shut)
//   breath: how deep and how fast it breathes
// `limp` isn't used here, but it is part of the design for ports.
const MOODS = {
  healthy: {
    sy: 1, ear: [.16, .10], bend: [.02, .13], limp: .05, lid: 0, melt: 0,
    mouth: 'cat', breath: [.012, 3.2],
  },
  tired: {
    sy: .96, ear: [.7, 1.0], bend: [.2, .3], limp: .35, lid: .52, melt: .12,
    mouth: 'flat', breath: [.018, 2.0],
  },
  sick: {
    sy: .94, ear: [1.55, 1.75], bend: [.3, .27], limp: .8, lid: .22, melt: .2,
    mouth: 'wobble', breath: [.016, 2.6],
  },
  verySick: {
    sy: .86, ear: [1.75, 1.85], bend: [.17, .14], limp: 1.2, lid: .72, melt: .95,
    mouth: 'flat', breath: [.03, 1.5],
  },
  sleeping: {
    sy: .88, ear: [1.65, 1.8], bend: [.27, .24], limp: .7, lid: 1, melt: .4,
    mouth: 'small', breath: [.035, 1.35],
  },
}

// Every moving part is a spring: [stiffness, damping]. Stiff springs snap, damped springs stop sooner.
const SPRINGS = {
  sy: [260, 13], lean: [120, 10], rot: [190, 16], px: [90, 15], melt: [40, 11],
  lid: [420, 34], lookX: [70, 14], lookY: [70, 14], open: [300, 22],
  pawLx: [220, 18], pawLy: [220, 18], pawRx: [220, 18], pawRy: [220, 18], foot: [260, 16],
  earL: [60, 11], earR: [60, 11], bendL: [60, 11], bendR: [60, 11],
  squint: [260, 24],
  prop: [120, 12],      // the blanket or ice bag arriving
}

// The outline of the body at rest, and the caramel patch round one eye.
const BODY = [
  [3, -250], [56, -239], [101, -203], [131, -146], [150, -78], [139, -20], [66, 0],
  [-60, 0], [-141, -18], [-153, -76], [-133, -143], [-104, -201], [-55, -240],
]
const PATCH = [
  [36, -250], [32, -190], [27, -140], [40, -100], [76, -84],
  [112, -100], [128, -140], [150, -180], [110, -250],
]

// Each ear is a chain of short pieces.
const EAR_PIECES = 6
const EAR_PIECE_LENGTH = 27
const EAR_WIDTHS = [21, 27, 31, 31, 27, 19]

const GRAVITY = 3000
const LONGEST_STEP = .05          // seconds. After a pause it carries on instead of jumping ahead.
const TICKS_PER_SECOND = 240      // small steps keep the springs steady
const BOIL_FRAMES = 4             // the wobbling outline repeats after this many drawings
const FULL_TURN = 2 * PI

// ---- 2. soft lines

// A smooth curve through all the points (a Catmull-Rom spline), with `pieces` short lines between each two.
function smooth(points, closed, pieces = 7) {
  const out = []
  const count = points.length
  const at = i => closed ? points[(i + count) % count] : points[clamp(i, 0, count - 1)]
  for (let i = 0; i < (closed ? count : count - 1); i++) {
    const [a, b, c, d] = [at(i - 1), at(i), at(i + 1), at(i + 2)]
    for (let j = 0; j < pieces; j++) {
      const t = j / pieces
      const t2 = t * t
      const t3 = t2 * t
      out.push([0, 1].map(q => .5 * (
        2 * b[q] + (c[q] - a[q]) * t +
        (2 * a[q] - 5 * b[q] + 4 * c[q] - d[q]) * t2 +
        (3 * b[q] - a[q] - 3 * c[q] + d[q]) * t3
      )))
    }
  }
  if (!closed) out.push(points[count - 1])
  return out
}

// A line whose width changes along the way, drawn as one filled shape.
// Stroking each short piece looks the same but takes many times longer.
function ribbon(ctx, points, width, colour) {
  const left = []
  const right = []
  const count = points.length
  for (let i = 0; i < count; i++) {
    const before = points[Math.max(0, i - 1)]
    const after = points[Math.min(count - 1, i + 1)]
    const length = Math.hypot(after[0] - before[0], after[1] - before[1]) || 1
    const half = width(Math.max(1, i)) / 2
    const x = -(after[1] - before[1]) / length * half
    const y = (after[0] - before[0]) / length * half
    left.push([points[i][0] + x, points[i][1] + y])
    right.push([points[i][0] - x, points[i][1] - y])
  }
  const roundEnd = (i, from) => {
    const half = width(Math.max(1, i)) / 2
    const angle = Math.atan2(from[1] - points[i][1], from[0] - points[i][0])
    ctx.arc(points[i][0], points[i][1], half, angle, angle - PI, true)
  }
  ctx.fillStyle = colour
  ctx.beginPath()
  left.forEach(p => ctx.lineTo(p[0], p[1]))
  roundEnd(count - 1, left[count - 1])
  for (let i = count - 1; i >= 0; i--) ctx.lineTo(right[i][0], right[i][1])
  roundEnd(0, right[0])
  ctx.closePath()
  ctx.fill()
}

// Ten points round an oval, turned by `angle`.
const oval = (x, y, radiusX, radiusY, angle = 0) => Array.from({ length: 10 }, (_, i) => {
  const a = i / 10 * 2 * PI
  const X = Math.cos(a) * radiusX
  const Y = Math.sin(a) * radiusY
  return [
    x + X * Math.cos(angle) - Y * Math.sin(angle),
    y + X * Math.sin(angle) + Y * Math.cos(angle),
  ]
})

const tracePath = (ctx, points) => points.forEach((p, i) => i ? ctx.lineTo(...p) : ctx.moveTo(...p))

// The ways a shape can be put on the canvas in one look. `frame` picks which wobble to use.
function makePens(ctx, look, frame) {
  const wobble = (p, i, seed) => {
    if (!look.boil) return p
    const moment = frame % BOIL_FRAMES * 9
    return [
      p[0] + noise(i * .23, seed + moment) * look.boil,
      p[1] + noise(i * .23, seed + 40 + moment) * look.boil,
    ]
  }

  const fill = (points, colour, shift = look.shift) => {
    ctx.fillStyle = colour
    ctx.beginPath()
    points.forEach((p, i) => {
      if (i) ctx.lineTo(p[0] + shift, p[1] + shift * .6)
      else ctx.moveTo(p[0] + shift, p[1] + shift * .6)
    })
    ctx.closePath()
    ctx.fill()
  }

  // A pressed brush line, or a few pencil passes.
  const ink = (points, seed, width = look.w, closed = false, colour = look.line) => {
    if (!width) return
    const line = closed ? points.concat([points[0], points[1]]) : points
    for (let pass = 0; pass < Math.max(1, look.passes); pass++) {
      const wobbled = line.map((p, i) => wobble(p, i, seed + pass * 13))
      const widthAt = i => {
        const taper = closed ? 1 : Math.min(1, Math.min(i, line.length - i) / (line.length * .22) + .35)
        const pressure = look.passes === 1
          ? 1 + .38 * noise(i * .09, seed + 3)
          : .8 + .5 * noise(i * .3, seed + pass)
        return Math.max(.8, width * taper * pressure)
      }
      ribbon(ctx, wobbled, widthAt, colour)
    }
  }

  // A filled shape with an outline.
  const shape = (points, colour, seed, width = look.w) => {
    const outline = smooth(points, true, 5)
    fill(outline, colour)
    ink(outline, seed, width, true)
  }

  const thin = look.w ? look.w * .82 : 6
  return { fill, ink, shape, thin }
}

// ---- 3. the bunny

class Bunny {
  constructor(options = {}) {
    this.look = options.look || 'print'
    this.calm = !!options.calm            // true: no movements of its own, for people who want less motion
    this.rand = options.rand || Math.random

    this.t = 0                              // its own clock, in seconds
    this.py = 0                             // height above the floor (up is negative)
    this.vy = 0                             // and how fast that changes
    this.air = false                        // jumping right now
    this.bits = []                          // puffs of dust and sneeze lines

    // s holds every spring: v is where it is, vel its speed, to where it wants to be.
    this.s = {}
    for (const k in SPRINGS) this.s[k] = { v: k === 'sy' ? 1 : 0, vel: 0, to: k === 'sy' ? 1 : 0 }
    this.paws()
    for (const k of ['pawLx', 'pawLy', 'pawRx', 'pawRy']) this.s[k].v = this.s[k].to

    // For each ear, a holds the angles of its pieces and w how fast they turn. root is where it grows
    // from the head and rv how fast that point moves.
    this.ears = [-1, 1].map(side => ({
      side,
      a: Array(EAR_PIECES).fill(side * .2),
      w: Array(EAR_PIECES).fill(0),
      root: null,
      rv: [0, 0],
    }))

    this.blinkAt = 1.5
    this.blink = 0
    this.nextIdle = 2                       // when it next does something by itself
    this.action = null                      // the movement going on, if any
    this.mood = null
    this.held = null                        // where a hand is pulling it, if one is
    this.gaze = null                        // where it is asked to look
    this.bubble = 0                         // the sleeping bubble at its nose
    this.setMood(options.mood || 'healthy', true)
  }

  // Where the front paws want to be: left x and y, right x and y.
  paws(leftX = -31, leftY = -24, rightX = 33, rightY = -24) {
    const s = this.s
    s.pawLx.to = leftX
    s.pawLy.to = leftY
    s.pawRx.to = rightX
    s.pawRy.to = rightY
  }

  // With `now` it changes at once instead of moving there.
  setMood(mood, now) {
    if (!MOODS[mood] || mood === this.mood) return
    const worse = this.mood && MOODS[mood].melt > MOODS[this.mood].melt
    this.mood = mood
    this.action = null
    this.rest()
    this.nextIdle = this.t + 1.6
    this.bubble = 0
    if (now) {
      for (const k of ['sy', 'melt', 'lid', 'earL', 'earR', 'bendL', 'bendR']) this.s[k].v = this.s[k].to
      this.s.prop.v = 1
      for (const ear of this.ears) {
        for (let i = 0; i < EAR_PIECES; i++) ear.a[i] = this.earTarget(ear, i)
      }
    } else {
      this.s.prop.v = 0
      this.s.sy.vel += worse ? -2.6 : 3
      if (mood === 'healthy') this.play('binky')
    }
    this.s.prop.to = 1
  }

  // Go back to how it sits in this mood.
  rest() {
    const mood = MOODS[this.mood]
    const s = this.s
    s.sy.to = mood.sy
    s.melt.to = mood.melt
    s.lid.to = mood.lid
    s.earL.to = mood.ear[0]
    s.earR.to = mood.ear[1]
    s.bendL.to = mood.bend[0]
    s.bendR.to = mood.bend[1]
    s.lean.to = s.rot.to = s.px.to = s.open.to = s.foot.to = s.squint.to = s.lookX.to = s.lookY.to = 0
    this.mouth = mood.mouth
    this.paws()
  }

  jump(speed) {
    this.vy = -speed
    this.air = true
  }

  play(name) {
    if (!ACTIONS[name]) return
    this.rest()
    this.action = { f: ACTIONS[name], t: 0, name }
  }

  poke() {
    this.play(this.mood === 'sleeping' ? 'stir' : this.mood === 'verySick' ? 'peek' : 'boop')
  }

  // Grab the top of the bunny and pull. dx, dy are in drawing units.
  pull(dx, dy) {
    this.held = [clamp(dx, -190, 190), clamp(dy, -190, 120)]
    this.action = null
  }

  letGo() {
    if (!this.held) return
    const dy = this.held[1]
    this.held = null
    this.rest()
    if (dy < -90 && MOODS[this.mood].melt < .3) this.jump(260)
    this.nextIdle = this.t + 2
  }

  // The angle that piece i of an ear wants to have.
  earTarget(ear, i) {
    const isLeft = ear.side < 0
    const s = this.s
    return ear.side * ((isLeft ? s.earL.v : s.earR.v) + (isLeft ? s.bendL.v : s.bendR.v) * i)
  }

  // Move on by dt seconds. Call this before every drawing.
  step(dt) {
    dt = Math.min(dt, LONGEST_STEP)
    const ticks = Math.max(1, Math.ceil(dt * TICKS_PER_SECOND))
    for (let i = 0; i < ticks; i++) this.tick(dt / ticks)
  }

  tick(dt) {
    this.t += dt
    this.decide(dt)
    this.moveSprings(dt)
    this.fall(dt)
    for (const ear of this.ears) this.moveEar(ear, dt)
    this.blinkAndBreatheOut(dt)
    this.moveBits(dt)
  }

  // Set where the springs should go: pulled by a hand, busy with a movement, or time for a new one.
  decide(dt) {
    const s = this.s
    if (this.held) {
      const [x, y] = this.held
      s.sy.to = clamp(1 - y / 260, .55, 1.72)
      s.lean.to = x / 230
      s.squint.to = clamp(Math.hypot(x, y) / 130, 0, 1)
      s.open.to = y < -110 ? .5 : 0
    } else if (this.action) {
      const action = this.action
      const was = action.t
      action.t += dt
      const passed = moment => was <= moment && action.t > moment
      const isOver = action.f(this, action.t, passed, dt) === false
      if (isOver && this.action === action) {
        this.action = null
        this.rest()
        this.nextIdle = this.t + 1.4 + this.rand() * 2.6
      }
    } else if (!this.calm && this.t > this.nextIdle) {
      const choices = IDLES[this.mood]
      this.play(choices[Math.floor(this.rand() * choices.length)])
    }
    if (!this.held && !this.action && this.gaze) {
      s.lookX.to = this.gaze[0]
      s.lookY.to = this.gaze[1]
    }
  }

  moveSprings(dt) {
    for (const k in SPRINGS) {
      const spring = this.s[k]
      const [stiffness, damping] = SPRINGS[k]
      spring.vel += (stiffness * (spring.to - spring.v) - damping * spring.vel) * dt
      spring.v += spring.vel * dt
    }
  }

  fall(dt) {
    if (!this.air) return
    this.vy += GRAVITY * dt
    this.py += this.vy * dt
    if (this.py < 0) return
    this.py = 0
    this.air = false
    this.s.sy.vel -= this.vy * .0062      // a faster landing squashes it more
    this.puff()
    this.vy = 0
  }

  // An ear is a chain of springs, dragged about by however the head moves.
  moveEar(ear, dt) {
    const root = this.earRoot(ear.side)
    if (ear.root) {
      const speed = [(root[0] - ear.root[0]) / dt, (root[1] - ear.root[1]) / dt]
      const pullX = clamp((speed[0] - ear.rv[0]) / dt, -9000, 9000)
      const pullY = clamp((speed[1] - ear.rv[1]) / dt, -9000, 9000)
      ear.rv = speed
      for (let i = 0; i < EAR_PIECES; i++) {
        const angle = ear.a[i]
        const softness = 1 - i * .1       // softer towards the tip
        const stiffness = 330 * softness
        const pieceBelow = i ? ear.a[i - 1] : angle
        const drag = (-pullX * Math.cos(angle) - pullY * Math.sin(angle)) * (.011 + i * .0035)
        const curl = i ? this.earTarget(ear, i) - this.earTarget(ear, i - 1) : 0
        ear.w[i] += (
          stiffness * (this.earTarget(ear, i) - angle) +
          260 * (pieceBelow - angle + curl) -
          (15 - i) * ear.w[i] +
          drag * 4
        ) * dt
      }
      this.limitEar(ear, dt)
    }
    ear.root = root
  }

  // Turn the pieces, and keep each one within a natural bend of the piece below it.
  limitEar(ear, dt) {
    const mostBend = .34
    for (let i = 0; i < EAR_PIECES; i++) {
      const angle = ear.a[i] + ear.w[i] * dt
      ear.a[i] = clamp(angle, -3.5, 3.5)
      if (angle !== ear.a[i]) ear.w[i] = 0
      if (!i) continue
      const curl = this.earTarget(ear, i) - this.earTarget(ear, i - 1)
      const extra = ear.a[i] - ear.a[i - 1] - curl
      if (Math.abs(extra) > mostBend) {
        ear.a[i] = ear.a[i - 1] + curl + Math.sign(extra) * mostBend
        ear.w[i] = mix(ear.w[i], ear.w[i - 1], .5)
      }
    }
  }

  blinkAndBreatheOut(dt) {
    this.blink = Math.max(0, this.blink - dt * 7.5)
    if (this.t > this.blinkAt) {
      this.blink = 1
      const isDoubleBlink = this.rand() < .2
      this.blinkAt = this.t + (isDoubleBlink ? .28 : 1.8 + this.rand() * 3.4)
    }
    if (this.mood !== 'sleeping' || this.action || this.held) {
      this.bubble = 0
      return
    }
    const breath = 4.6                    // seconds: the bubble grows, then shrinks away
    const part = (this.t % breath) / breath
    this.bubble = part < .8
      ? .25 + .75 * Math.abs(Math.sin(this.t * 1.35)) * (.4 + part)
      : Math.max(0, this.bubble - dt * 9)
  }

  moveBits(dt) {
    for (const bit of this.bits) {
      bit.t += dt
      bit.x += bit.vx * dt
      bit.y += bit.vy * dt
      bit.vy += (bit.g || 0) * dt
      bit.vx *= 1 - 2 * dt
    }
    this.bits = this.bits.filter(bit => bit.t < bit.life)
  }

  // Dust on both sides when it lands.
  puff() {
    if (this.calm) return
    for (const side of [-1, 1]) {
      for (let i = 0; i < 2; i++) {
        this.bits.push({
          kind: 'dust', x: side * (135 + i * 18), y: -6 - i * 9, vx: side * (150 + i * 70), vy: -40 - i * 30,
          r: 11 - i * 3, t: 0, life: .42,
        })
      }
    }
  }

  // Bend a point of the resting drawing into the current pose.
  D(x, y) {
    const s = this.s
    const [breathDepth, breathSpeed] = MOODS[this.mood].breath
    const height = clamp(s.sy.v + Math.sin(this.t * breathSpeed) * breathDepth, .4, 1.9)
    const up = clamp(-y / 250, -.1, 1.2)      // 0 at the floor, 1 at the top of the head
    const melt = s.melt.v
    // Squashed means wider, stretched means thinner.
    let X = x * Math.pow(height, -.62) * (1 + melt * .3 * (1 - up * .75))
    let Y = y * height * (1 - melt * .36)
    X += s.lean.v * 120 * Math.pow(Math.max(0, up), 1.35)
    // Turn it round a point in its belly.
    const belly = -105
    const cos = Math.cos(s.rot.v)
    const sin = Math.sin(s.rot.v)
    Y -= belly;
    [X, Y] = [X * cos - Y * sin, X * sin + Y * cos]
    Y += belly
    return [X + s.px.v, Y + this.py]
  }

  earRoot(side) {
    return this.D(side * 55 + (side > 0 ? 3 : 0), -214)
  }

  // Points along an ear, from the head to the tip.
  earChain(ear) {
    const length = EAR_PIECE_LENGTH * (ear.side < 0 ? 1.03 : .98)
    const lowest = -15 + Math.min(0, this.py)      // an ear lies on the floor, it doesn't go through it
    const out = [ear.root || this.earRoot(ear.side)]
    for (let i = 0; i < EAR_PIECES; i++) {
      const [x, y] = out[i]
      out.push([x + Math.sin(ear.a[i]) * length, Math.min(lowest, y - Math.cos(ear.a[i]) * length)])
    }
    return out
  }

  // A point of the face. It slides along with where the bunny looks.
  face(x, y, depth = 1) {
    return this.D(x + this.s.lookX.v * 15 * depth, y + this.s.lookY.v * 9 * depth)
  }

  // ---- drawing, from back to front

  draw(ctx, look = LOOKS[this.look]) {
    const pens = makePens(ctx, look, this.calm ? 0 : Math.floor(this.t * 7))
    this.drawFloor(ctx, look)
    const tail = this.D(148, -46)
    pens.shape(oval(tail[0] + 6, tail[1], 25, 22), look.fur, 5)
    this.drawBody(ctx, look, pens)
    for (const ear of this.ears) this.drawEar(look, pens, ear)
    this.drawFeet(look, pens)
    this.drawFace(ctx, look, pens)
    if (this.mood === 'sick') this.drawBlanket(ctx, look, pens)
    else this.drawPaws(ctx, look, pens)
    if (this.mood === 'verySick' && !this.loaded) this.drawIceBag(look, pens)
    for (const bit of this.bits) this.drawBit(ctx, look, pens, bit)
  }

  // The shadow on the floor gets smaller while it jumps.
  drawFloor(ctx, look) {
    const size = clamp(1 + this.py / 260, .35, 1)
    ctx.fillStyle = look.floor
    ctx.beginPath()
    ctx.ellipse(this.s.px.v + 4, 7, 172 * size * (1 + this.s.melt.v * .28), 13 * size, 0, 0, FULL_TURN)
    ctx.fill()
  }

  drawBody(ctx, look, { fill, ink }) {
    const body = smooth(BODY.map(p => this.D(p[0], p[1])), true, 7)
    const insideBody = paint => {
      ctx.save()
      ctx.beginPath()
      tracePath(ctx, body)
      ctx.clip()
      paint()
      ctx.restore()
    }
    fill(body, look.fur, 0)
    if (!look.w) {
      insideBody(() => {
        const ground = this.D(0, 6)
        ctx.fillStyle = look.shade
        ctx.beginPath()
        ctx.ellipse(ground[0] + 26, ground[1] + 6, 190 * (1 + this.s.melt.v * .3), 34, -.04, 0, FULL_TURN)
        ctx.fill()
      })
    }
    insideBody(() => fill(smooth(PATCH.map(p => this.face(p[0], p[1], .55)), true, 5), look.ear2))
    ink(body, 1, look.w, true)
  }

  drawEar(look, { fill, ink }, ear) {
    const chain = this.earChain(ear)
    const isRight = ear.side > 0
    const left = []
    const right = []
    const innerLeft = []
    const innerRight = []
    for (let i = 0; i <= EAR_PIECES; i++) {
      const before = chain[Math.max(0, i - 1)]
      const after = chain[Math.min(EAR_PIECES, i + 1)]
      const length = Math.hypot(after[0] - before[0], after[1] - before[1]) || 1
      // (sideX, sideY) points straight out of the side of the ear.
      const sideX = -(after[1] - before[1]) / length
      const sideY = (after[0] - before[0]) / length
      const width = (EAR_WIDTHS[i] ?? 0) * (isRight ? 1.03 : .97)
      const [x, y] = chain[i]
      if (i < EAR_PIECES) {
        left.push([x + sideX * width, y + sideY * width])
        right.push([x - sideX * width, y - sideY * width])
      }
      if (i > 0 && i < EAR_PIECES) {
        const inner = width * (i === 1 ? .3 : .5)
        const offset = ear.side * -4
        innerLeft.push([x + sideX * (inner + offset), y + sideY * (inner + offset)])
        innerRight.push([x - sideX * (inner - offset), y - sideY * (inner - offset)])
      }
    }
    const tip = chain[EAR_PIECES]
    const outline = smooth(left.concat([tip], right.reverse()), false, 6)
    const base = this.D(ear.side * 55, -188)
    fill(outline.concat([base]), isRight ? look.ear2 : look.fur, isRight ? look.shift * .6 : 0)
    const last = chain[EAR_PIECES - 1]
    const innerTip = [mix(last[0], tip[0], .35), mix(last[1], tip[1], .35)]
    fill(smooth(innerLeft.concat([innerTip], innerRight.reverse()), true, 4), look.pink, look.shift * .6)
    ink(outline, 20 + ear.side, look.w)
  }

  drawFeet(look, { shape }) {
    for (const side of [-1, 1]) {
      const lift = side > 0 ? this.s.foot.v : 0      // only the right foot taps
      const foot = this.D(side * 82 * (1 + this.s.melt.v * .12), -7)
      const x = foot[0] + (this.air ? side * 10 : 0)
      const y = this.air ? foot[1] + 12 : Math.min(foot[1], -7)
      const angle = side * (this.air ? .5 : .04) - lift * .5
      shape(oval(x, y - lift * 26, 38, 16, angle), look.w ? look.fur : look.shade, 30 + side, look.w * .9)
    }
  }

  // Wrapped round it like a burrito.
  drawBlanket(ctx, look, { ink, shape }) {
    const arrived = this.s.prop.v
    const at = (x, y) => {
      const p = this.D(x, y)
      return [p[0], p[1] + (1 - arrived) * 90 * (y < -30 ? 1 : 0)]
    }
    shape([
      at(-146, -112), at(-96, -84), at(-30, -64), at(34, -62), at(98, -80), at(144, -112),
      at(172, -62), at(168, -8), at(60, 6), at(-60, 6), at(-168, -8), at(-172, -60),
    ], look.cloth, 50)
    const fold = smooth([at(-140, -96), at(-60, -58), at(28, -30), at(74, 3)], false, 7)
    if (look.w) ink(fold, 52, look.w * .8)
    else this.line(ctx, fold, 5, '#C44A38')
    for (const [x, y] of [[-112, -44], [-58, -20], [70, -36], [118, -54], [122, -18], [-10, -10]]) {
      const dot = at(x, y)
      ctx.fillStyle = look.fur
      ctx.beginPath()
      ctx.arc(dot[0], dot[1], 5, 0, 7)
      ctx.fill()
    }
  }

  drawPaws(ctx, look, { shape }) {
    const s = this.s
    const white = look.w ? look.fur : '#fff'
    for (const side of [-1, 1]) {
      const paw = side < 0 ? this.D(s.pawLx.v, s.pawLy.v) : this.D(s.pawRx.v, s.pawRy.v)
      const isWaving = this.action && this.action.name === 'wave' && side > 0 && paw[1] < -70
      if (isWaving) {      // a short arm that grows out of the body
        const shoulder = this.D(106, -58)
        const elbow = [mix(shoulder[0], paw[0], .6) + 6, mix(shoulder[1], paw[1], .45)]
        const arm = smooth([shoulder, elbow, paw], false, 9)
        if (look.w) this.line(ctx, arm, 30 + look.w * 1.9, look.line)
        this.line(ctx, arm, 30, white)
        ctx.fillStyle = look.fur
        ctx.beginPath()
        ctx.arc(shoulder[0] - 6, shoulder[1] + 4, 23, 0, 7)
        ctx.fill()
      }
      shape(oval(paw[0], paw[1], 19, 15, side * .15), white, 40 + side, look.w * .85)
    }
  }

  drawIceBag(look, { shape }) {
    const [x, top] = this.D(-6, -252)
    const sway = Math.sin(this.t * 1.5) * 1.5 + this.s.lean.vel * 5
    const y = top - (1 - this.s.prop.v) * 160
    shape([
      [x - 52, y + 6], [x - 40, y - 20], [x - 14 + sway, y - 34], [x + 16 + sway, y - 33],
      [x + 44, y - 18], [x + 54, y + 8], [x + 10, y + 17],
    ], look.ice, 60)
    shape(oval(x + sway * 1.6, y - 40, 15, 9), look.w ? look.fur : '#DDF0F6', 61, look.w * .8)
  }

  drawBit(ctx, look, { thin }, bit) {
    const left = 1 - bit.t / bit.life      // 1 when new, 0 when gone
    ctx.globalAlpha = Math.min(1, left * 1.6)
    if (bit.kind === 'dust') {
      ctx.fillStyle = look.w ? look.fur : look.shade
      ctx.beginPath()
      ctx.arc(bit.x + this.s.px.v, bit.y, bit.r * (.6 + bit.t * 2.2), 0, 7)
      ctx.fill()
    }
    if (bit.kind === 'line') {
      ctx.strokeStyle = look.w ? look.line : look.fur
      ctx.lineWidth = thin
      ctx.lineCap = 'round'
      const speed = Math.hypot(bit.vx, bit.vy) || 1
      ctx.beginPath()
      ctx.moveTo(bit.x, bit.y)
      ctx.lineTo(bit.x + bit.vx / speed * 24 * left, bit.y + bit.vy / speed * 24 * left)
      ctx.stroke()
    }
    ctx.globalAlpha = 1
  }

  drawFace(ctx, look, pens) {
    for (const side of [-1, 1]) {
      this.drawEye(ctx, look, pens, side)
      // Cheeks: two quick strokes, not a soft blush.
      const cheek = this.face(side * 100, -86, .8)
      ctx.strokeStyle = look.pink
      ctx.lineWidth = look.w ? 6 : 7
      ctx.lineCap = 'round'
      for (const k of [-1, 1]) {
        ctx.beginPath()
        ctx.moveTo(cheek[0] + k * 7 + 4, cheek[1] - 6)
        ctx.lineTo(cheek[0] + k * 7 - 3, cheek[1] + 7)
        ctx.stroke()
      }
    }

    const isStill = this.calm || this.mood === 'verySick'
    const sniffing = Math.max(0, Math.sin(this.t * 1.1)) * Math.sin(this.t * 21) * 2.1
    const twitch = isStill ? 0 : sniffing + (this.twitch || 0)
    const nose = this.face(0, -99 - twitch * .5, 1.35)
    this.drawMouth(ctx, look, pens, nose)

    const [x, y] = nose
    const side = y - 5 - twitch
    const noseShape = smooth([[x - 9, side], [x, y - 7], [x + 9, side], [x + 1, y + 5]], true, 4)
    pens.fill(noseShape, look.pink, 0)
    if (look.w) pens.ink(noseShape, 85, pens.thin * .6, true)
    if (this.bubble > .05) this.drawBubble(ctx, look, pens, nose)
  }

  drawEye(ctx, look, { ink, thin }, side) {
    const [x, y] = this.face(side * 63, -113)
    const lid = clamp(Math.max(this.s.lid.v, this.blink), 0, 1)
    const squint = clamp(this.s.squint.v, 0, 1)
    const width = look.w ? 12.5 : 13.5
    const height = look.w ? 16.5 : 17.5

    if (squint > .5) {      // squeezed shut: > <
      const k = 15 * side
      const corner = [[x + k, y - 11], [x - k * .6, y], [x + k, y + 9]]
      ink(smooth(corner, false, 5), 70 + side, thin)
      if (!look.w) this.line(ctx, corner, thin, look.line)
      return
    }
    if (lid > .85) {        // closed: a soft curve
      const curve = smooth([[x - 15, y + 1], [x, y + 9], [x + 15, y + 1]], false, 5)
      if (look.w) ink(curve, 72 + side, thin)
      else this.line(ctx, curve, thin, look.line)
      return
    }
    // Open: only the part below the lid is drawn.
    const lidY = y - height + lid * height * 1.7
    ctx.save()
    ctx.beginPath()
    ctx.rect(x - 40, lidY, 80, 60)
    ctx.clip()
    ctx.fillStyle = look.line
    ctx.beginPath()
    ctx.ellipse(x, y, width, height, side * .06, 0, 7)
    ctx.fill()
    ctx.fillStyle = look.fur      // the light in the eye
    ctx.beginPath()
    ctx.ellipse(x - 4, y - 6 + lid * 8, 3.6, 4.4, -.4, 0, 7)
    ctx.fill()
    ctx.restore()
    if (lid > .2) {
      const sad = { sick: 7, verySick: 5, tired: 2.5 }[this.mood] || 0
      const lidLine = [[x - 17, lidY + sad * -side], [x + 17, lidY + sad * side]]
      if (look.w) ink(smooth(lidLine, false, 8), 74 + side, thin)
      else this.line(ctx, lidLine, thin, look.line)
    }
  }

  drawMouth(ctx, look, pens, [x, noseY]) {
    const y = noseY + 14
    const open = clamp(this.s.open.v, 0, 1.2)
    const line = (points, seed) => {
      const curve = smooth(points, false, 6)
      if (look.w) pens.ink(curve, seed, pens.thin * .9)
      else this.line(ctx, curve, pens.thin * .9, look.line)
    }
    if (open > .12) {
      this.drawOpenMouth(ctx, look, pens, x, y, open)
    } else if (this.mouth === 'cat') {
      line([[x, noseY + 5], [x - 3, y + 1], [x - 12, y + 3], [x - 18, y - 3]], 80)
      line([[x, noseY + 5], [x + 3, y + 1], [x + 12, y + 3], [x + 18, y - 4]], 81)
    } else if (this.mouth === 'wobble') {
      line([[x - 17, y + 5], [x - 9, y], [x - 1, y + 5], [x + 8, y], [x + 16, y + 4]], 82)
    } else if (this.mouth === 'small') {
      line([[x - 6, y], [x, y + 3], [x + 6, y]], 83)
    } else {
      line([[x - 11, y + 3], [x, y + 1], [x + 11, y + 4]], 84)
    }
  }

  drawOpenMouth(ctx, look, { fill }, x, y, open) {
    const width = 13 + open * 5
    const depth = open * 30
    const mouth = smooth([
      [x - width, y], [x, y - 3], [x + width, y],
      [x + width * .72, y + depth * .75], [x, y + depth], [x - width * .72, y + depth * .75],
    ], true, 5)
    fill(mouth, look.line, 0)
    ctx.save()
    ctx.beginPath()
    tracePath(ctx, mouth)
    ctx.clip()
    ctx.fillStyle = look.pink      // the tongue
    ctx.beginPath()
    ctx.ellipse(x, y + depth * .95, width * .7, depth * .42, 0, 0, 7)
    ctx.fill()
    if (this.mouth !== 'yawn' && open > .4) {
      ctx.fillStyle = '#fff'       // the front teeth
      ctx.fillRect(x - 5.5, y - 5, 11, 12)
    }
    ctx.restore()
  }

  drawBubble(ctx, look, { ink, thin }, [noseX, noseY]) {
    const radius = 27 * this.bubble
    const x = noseX + 14 + radius * .8
    const y = noseY + radius * .3
    ctx.globalAlpha = .75
    ctx.fillStyle = look.ice
    ctx.beginPath()
    ctx.ellipse(x, y, radius, radius * .94, 0, 0, 7)
    ctx.fill()
    ctx.globalAlpha = 1
    if (look.w) ink(smooth(oval(x, y, radius, radius * .94), true, 4), 86, thin * .6, true)
  }

  // A plain line, for the look without an outline.
  line(ctx, points, width, colour) {
    ctx.strokeStyle = colour
    ctx.lineWidth = width
    ctx.lineCap = ctx.lineJoin = 'round'
    ctx.beginPath()
    tracePath(ctx, points)
    ctx.stroke()
  }
}

// ---- 4. the movements

// Each one gets the bunny, the seconds since it began, and at(). at(t) is true once, at the moment t passes.
// It returns false when it is finished.
const ACTIONS = {
  // The happy twisting jump real rabbits do.
  binky(b, t, at) {
    const s = b.s
    if (at(0)) {
      s.sy.to = .66
      s.earL.to = s.earR.to = .5
      s.lookY.to = .5
    }
    if (at(.24)) {
      s.sy.to = 1.16
      b.jump(860)
      b.mouth = 'cat'
      s.open.to = 1
      s.rot.to = .5
      s.lean.to = .3
      b.paws(-66, -70, 70, -78)
    }
    if (at(.46)) {
      s.rot.to = -.36
      s.lean.to = -.35
    }
    if (at(.66)) {
      s.rot.to = 0
      s.lean.to = 0
      s.sy.to = 1
    }
    if (at(.95)) s.sy.to = .8
    if (at(1.08)) {
      s.sy.to = 1.06
      b.jump(430)
      b.paws()
    }
    if (at(1.4)) {
      s.sy.to = 1
      s.open.to = 0
    }
    return t < 2
  },

  // One hop to a side and one back.
  hop(b, t, at) {
    const s = b.s
    if (at(0)) b.hopDir = b.rand() < .5 ? -1 : 1
    const side = b.hopDir
    for (const [start, distance] of [[0, 46], [.62, 0]]) {
      const facing = start ? -side : side
      if (at(start)) {
        s.sy.to = .8
        s.lookX.to = facing
      }
      if (at(start + .14)) {
        b.jump(400)
        s.sy.to = 1.06
        s.px.to = side * distance
        s.lean.to = facing * .14
      }
      if (at(start + .42)) {
        s.sy.to = 1
        s.lean.to = 0
      }
    }
    return t < 1.6
  },

  look(b, t, at) {
    const s = b.s
    if (at(0)) {
      s.lookX.to = -1
      s.lookY.to = -.4
      s.earL.to -= .1
      s.bendR.to += .05
    }
    if (at(.9)) {
      s.lookX.to = 1
      s.lookY.to = -.1
      s.lean.to = .08
    }
    if (at(1.7)) {
      s.lookX.to = .2
      s.lean.to = 0
    }
    return t < 2.1
  },

  earFlick(b, t, at) {
    if (at(0)) b.ears[0].w[1] -= 26
    if (at(.16)) b.ears[0].w[2] += 24
    if (at(.5)) {
      b.ears[1].w[2] += 22
      b.blink = 1
    }
    return t < 1.1
  },

  // Wash the left ear with both paws.
  groom(b, t, at) {
    const s = b.s
    if (at(0)) {
      s.lean.to = -.2
      s.earL.to = 1.95
      s.bendL.to = .2
      s.lookX.to = -1
      s.lookY.to = .5
    }
    if (at(.35)) s.lid.to = 1
    if (t > .35 && t < 2) {
      const rub = Math.sin((t - .35) * 13) * 15
      b.paws(-124, -92 + rub, -92, -80 + rub)
      s.lookY.to = .5 + rub * .02
    }
    if (at(2)) {
      b.rest()
      s.lean.to = .05
    }
    return t < 2.4
  },

  // Three taps with a foot.
  thump(b, t, at) {
    const s = b.s
    for (const start of [0, .3, .6]) {
      if (at(start)) s.foot.to = 1
      if (at(start + .13)) {
        s.foot.to = 0
        s.sy.vel -= .5
      }
    }
    if (at(0)) {
      s.lookY.to = -.2
      s.squint.to = 0
    }
    return t < 1.2
  },

  // What it does when it is poked.
  boop(b, t, at) {
    const s = b.s
    const isHealthy = b.mood === 'healthy'
    if (at(0)) {
      s.sy.to = .74
      s.squint.to = 1
      s.earL.to += .35
      s.earR.to += .35
    }
    if (at(.2)) {
      s.sy.to = 1.1
      b.jump(isHealthy ? 420 : 170)
    }
    if (at(.42)) {
      b.rest()
      s.sy.to = 1
      s.open.to = isHealthy ? .7 : 0
    }
    if (at(1)) b.rest()
    return t < 1.3
  },

  wave(b, t, at) {
    const s = b.s
    if (at(0)) {
      s.lean.to = -.12
      s.open.to = .7
    }
    if (t < 1.5) b.paws(-31, -24, 158 + Math.sin(t * 16) * 13, -132)
    else b.paws()
    if (at(1.5)) b.rest()
    return t < 1.9
  },

  yawn(b, t, at) {
    const s = b.s
    if (at(0)) {
      b.mouth = 'yawn'
      s.lid.to = .8
      s.sy.to = 1.02
    }
    if (at(.4)) {
      s.open.to = 1.15
      s.lid.to = 1
      s.sy.to = 1.14
      s.earL.to += .5
      s.earR.to += .4
      b.paws(-31, -24, 24, -74)
    }
    if (at(1.6)) {
      b.rest()
      s.sy.to = .88
    }
    if (at(1.8)) b.rest()
    return t < 2.3
  },

  // Nods off, then wakes with a start.
  nod(b, t, at) {
    const s = b.s
    if (t < 1.7) {
      s.lid.to = mix(.55, 1, clamp(t / 1.2, 0, 1))
      s.lean.to = .3 * clamp(t / 1.7, 0, 1)
      s.lookY.to = 1.3 * clamp(t / 1.7, 0, 1)
    }
    if (at(1.75)) {
      b.rest()
      s.sy.vel += 4
      s.lid.to = 0
      b.ears[0].w[3] -= 15
      b.ears[1].w[3] += 15
    }
    if (at(2.5)) s.lookX.to = -.8
    if (at(3)) {
      s.lookX.to = 0
      s.lid.to = .52
    }
    return t < 3.4
  },

  sneeze(b, t, at) {
    const s = b.s
    if (at(0)) {
      s.lookY.to = -.8
      s.sy.to = 1.04
      s.lid.to = .5
    }
    if (at(.45)) s.sy.to = 1
    if (at(.7)) {
      s.sy.to = 1.16
      s.lookY.to = -1.5
      s.open.to = .5
      s.lid.to = 1
      s.lean.to = -.12
    }
    if (at(1.1)) {
      s.sy.to = .62
      s.squint.to = 1
      s.open.to = .3
      s.lookY.to = 1.6
      s.lean.to = .18
      const nose = b.face(0, -92, 1.35)
      for (let i = 0; i < 7; i++) {
        const angle = PI * (.12 + i * .127)
        b.bits.push({
          kind: 'line', x: nose[0] + Math.cos(angle) * 60, y: nose[1] + 34 + Math.sin(angle) * 22,
          vx: Math.cos(angle) * 420, vy: Math.sin(angle) * 160, t: 0, life: .36,
        })
      }
    }
    if (at(1.28)) {
      b.rest()
      s.sy.to = 1.02
      b.twitch = 2
    }
    if (at(1.8)) {
      b.rest()
      b.twitch = 0
      s.lid.to = .5
    }
    return t < 2.4
  },

  shiver(b, t) {
    const isShaking = t < 1.1
    b.s.px.to = isShaking ? Math.sin(t * 62) * 5 : 0
    b.s.squint.to = isShaking ? .7 : 0
    return t < 1.4
  },

  peek(b, t, at) {
    const s = b.s
    if (at(0)) {
      s.lid.to = .15
      s.lookY.to = -.6
      s.sy.to = .95
      s.earL.to -= .25
    }
    if (at(.8)) s.lookX.to = .7
    if (at(1.5)) {
      b.rest()
      s.sy.vel -= 1.2
    }
    return t < 2
  },

  sigh(b, t, at) {
    const s = b.s
    if (at(0)) s.sy.to = 1.02
    if (at(.8)) {
      s.sy.to = .78
      s.open.to = .25
    }
    if (at(1.5)) b.rest()
    return t < 2.2
  },

  // Moves in its sleep when it is poked.
  stir(b, t, at) {
    const s = b.s
    if (at(0)) {
      s.sy.vel += 1.6
      b.ears[0].w[2] -= 20
    }
    if (at(.3)) s.lookX.to = -.7
    if (at(1.1)) s.lookX.to = 0
    return t < 1.6
  },

  // Runs in its sleep.
  dream(b, t, at) {
    for (const start of [0, .22, .44]) {
      if (at(start)) b.s.foot.to = .5
      else if (at(start + .11)) b.s.foot.to = 0
    }
    if (at(.3)) b.ears[1].w[3] += 16
    return t < 1.2
  },
}

// What it may do by itself in each mood. A name that is there twice is chosen twice as often.
const IDLES = {
  healthy: ['look', 'earFlick', 'groom', 'hop', 'binky', 'thump', 'wave'],
  tired: ['yawn', 'nod', 'nod', 'earFlick'],
  sick: ['sneeze', 'shiver', 'look'],
  verySick: ['sigh', 'peek'],
  sleeping: ['dream', 'stir'],
}

// These names are used by the app, the tests and the ports, so they must stay.
Object.assign(root, {
  BUNNY_TOOLS: { clamp, mix, noise, smooth, ribbon },
  Bunny,
  BUNNY_LOOKS: LOOKS,
  BUNNY_MOODS: MOODS,
  BUNNY_ACTIONS: ACTIONS,
})
})(typeof window === 'undefined' ? globalThis : window)
