// The things that fall on the bunny's head and stay there, swaying, and the bunny that feels their weight.
// The same as Sources/BunnyMotion/Pile.swift on the Mac. Same units as the bunny; y grows downwards.
//
//   LoadedBunny   the bunny from bunny.js, plus a weight on its head
//   Pile          the things themselves: falling, landing, dragged off, thrown away
(function (root) {
'use strict'

const { Bunny, BUNNY_TOOLS: { clamp, mix, noise } } = root

// How far each spring moves the picture, to tell which movements can be seen.
const VISIBLE = {
  sy: 250, lean: 120, rot: 150, px: 1, melt: 100,
  lid: 30, lookX: 15, lookY: 9, open: 30, squint: 15,
  pawLx: 1, pawLy: 1, pawRx: 1, pawRy: 1, foot: 26, prop: 90,
  earL: 60, earR: 60, bendL: 60, bendR: 60,
}
const PUSHED_OUT = 1.35                               // the angle of an ear under a heavy load
const NEEDS_FREE_HEAD = ['binky', 'groom', 'wave']    // movements that make no sense with things on its head

// The bunny plus a weight on its head: it sinks under it, and its ears get pushed out.
class LoadedBunny extends Bunny {
  constructor(options) {
    super(options)
    this.weight = 0          // 0 is nothing, 1 is as heavy as it gets
    this.sink = 0            // how far it is pressed down right now
    this.sinkV = 0           // how fast that changes
    this.onlyIdle = null     // the one movement it may make by itself, or null for any
  }

  // `joy` false: no jump for joy.
  setMood(mood, now, joy = true) {
    super.setMood(mood, now)
    if (!joy && this.action && this.action.name === 'binky') {
      this.action = null
      this.rest()
    }
  }

  play(name) {
    if (this.idling && this.onlyIdle) name = this.onlyIdle
    else if (this.idling && this.weight > 0 && NEEDS_FREE_HEAD.includes(name)) name = 'look'
    super.play(name)
  }

  lookAhead() {
    if (this.action || this.held) return
    this.s.lookX.to = 0
    this.s.lookY.to = 0
  }

  // No blinking and no movements of its own for a while. For pictures.
  stayStill() {
    this.nextIdle = this.blinkAt = this.t + 5
  }

  // Something landed on its head.
  thud(speed) {
    this.sinkV += speed * 0.0075
    if (speed > 300) this.blink = 1
  }

  earTarget(ear, i) {
    const { earL, earR, bendL, bendR } = this.s
    const isLeft = ear.side < 0
    const out = isLeft ? earL.v : earR.v
    const bend = isLeft ? bendL.v : bendR.v
    const pushed = mix(out, Math.max(out, PUSHED_OUT), clamp((this.sink || 0) * 2, 0, 1))
    return ear.side * (pushed + bend * i)
  }

  tick(dt) {
    this.idling = !this.action && !this.held && this.t + dt > this.nextIdle
    super.tick(dt)
    this.idling = false
    const isMoving = Math.abs(this.sink) + Math.abs(this.sinkV) > 1e-4
    if (this.weight > 0 || isMoving) {
      this.sinkV += (230 * (this.weight - this.sink) - 13 * this.sinkV) * dt
      this.sink += this.sinkV * dt
    }
  }

  // Where a point of the body is. Pressed down means a lower height, only while this is worked out.
  D(x, y) {
    if (!this.sink) return super.D(x, y)
    const height = this.s.sy
    const was = height.v
    height.v = was - this.sink * 0.2
    const point = super.D(x, y)
    height.v = was
    return point
  }

  // How often it needs drawing. An app about slow PCs must not slow one down.
  get picturesPerSecond() {
    let fastest = 0
    for (const name of Object.keys(VISIBLE)) {
      fastest = Math.max(fastest, Math.abs(this.s[name].vel) * VISIBLE[name])
    }
    for (const ear of this.ears) fastest = Math.max(fastest, Math.max(...ear.w.map(Math.abs)) * 25)

    const isJumping = this.action && ['binky', 'hop', 'boop'].includes(this.action.name)
    if (this.held || this.air || isJumping || fastest > 160) return 60
    if (this.blink > 0 || this.bits.length || fastest > 45) return 30
    return this.action || fastest > 6 ? 15 : 10       // slow movements look the same with fewer pictures
  }
}

// ---- the pile

// Sizes are half a side, as every thing is a square.
const SMALLEST = 27
const BIGGEST = 72
const DISK_SIZE = 42                 // a full disk isn't a share of memory, so its size never changes
const DISK_SIZE_LEADING = 64         // when the disk is the main problem

const GRAVITY = 2600
const START_HEIGHT = -900            // above the window
const SINKS_IN = 26                  // how deep a thing can press into what it lands on
const REACH = 190                    // how far from the middle of the head a thing can lean
const PULLED_CLEAR = 95              // a thing dragged further out than this has been taken off
const LEAVING_SECONDS = 0.6
const STEPS_PER_SECOND = 240         // small steps keep the stack from jittering

// Every thing is in one of these phases:
//   waiting   not dropped yet
//   stacked   falling, or lying on the pile once `landed`
//   held      in the person's hand
//   aside     taken off, hanging there while the app asks
//   leaving   thrown away, fading
class Pile {
  constructor() {
    this.items = []                  // from the bottom up
    this.supportWas = null           // where the top of the head was in the last step
    this.clock = 0
  }

  // Area follows the share of the PC it takes, within sizes that can be seen and still fit.
  static half(share) {
    return clamp(BIGGEST * Math.sqrt(share / 0.4), SMALLEST, BIGGEST)
  }
  static sizeOf(load, leads) {
    if (load.kind === 'disk') return leads ? DISK_SIZE_LEADING : DISK_SIZE
    return Pile.half(load.share)
  }
  static alpha(item) {
    return item.phase === 'leaving' ? Math.max(0, 1 - item.age / LEAVING_SECONDS) : 1
  }

  get isEmpty() { return !this.items.length }
  get isWaiting() { return this.items.some(i => i.phase === 'waiting') }
  get weight() {
    let share = 0
    for (const item of this.items) {
      if (item.phase === 'stacked' && item.landed) share += item.share
    }
    return Math.min(1, share / 0.6)
  }

  // Drops new things on the head, the first one after `after` seconds.
  // The biggest must come first, so that it lands at the bottom.
  drop(things, after) {
    this.supportWas = null
    this.items = things.map((thing, i) => {
      const side = i % 2 ? -1 : 1
      const offset = i ? side * (8 + 9 * Math.abs(noise(i * 1.7, 3))) : 0
      return {
        id: thing.id, half: thing.half, share: thing.share, isBusy: thing.isBusy,
        phase: 'waiting', age: 0, landed: false,
        x: offset * 3, y: START_HEIGHT, vx: 0, vy: 0,
        angle: side * 0.6, spin: 0,
        offset,                                                      // from the middle of what it lies on
        tilt: side * (0.07 + 0.09 * Math.abs(noise(i * 2.3, 8))),    // the angle it rests at
        delay: after + i * 0.34,
        goal: [0, 0],                                                // where the hand is
      }
    })
  }

  clear() { this.items = [] }
  get(id) { return this.items.find(i => i.id === id) }

  // The id of the thing at a point, or null. The top one wins.
  hit(x, y) {
    const isAt = i => Math.abs(x - i.x) < i.half + 3 && Math.abs(y - i.y) < i.half + 3
    const under = this.items.filter(i => i.phase === 'stacked' && i.landed && isAt(i))
    return under.length ? under[under.length - 1].id : null
  }

  // ---- taking things off

  hold(id, x, y) {
    const item = this.get(id)
    if (!item) return
    item.phase = 'held'
    item.goal = [x, y]
  }

  // Lets go. True when it was pulled clear of the pile; it then hangs there until `putBack` or `remove`.
  release(id) {
    const item = this.get(id)
    if (!item || item.phase !== 'held') return false
    if (Math.abs(item.goal[0]) > item.half + PULLED_CLEAR) {
      item.phase = 'aside'
      return true
    }
    this.putBack(id)
    return false
  }

  // Back on top of the pile, falling from just above it.
  putBack(id) {
    const item = this.get(id)
    if (!item || !['held', 'aside'].includes(item.phase)) return
    this.items = this.items.filter(other => other !== item)
    const tops = this.items.filter(other => other.phase === 'stacked').map(other => other.y - other.half)
    const top = Math.min(...tops, -250)
    item.phase = 'stacked'
    item.landed = false
    item.vx = 0
    item.vy = 0
    item.y = Math.min(item.y, top - item.half - 60)
    this.items.push(item)
  }

  // Throws it off to the side it is already on.
  remove(id) {
    const item = this.get(id)
    if (!item) return
    const side = item.x < 0 ? -1 : 1
    item.phase = 'leaving'
    item.age = 0
    item.vx = 260 * side
    item.vy = -620
    item.spin = 7 * side
  }

  // ---- how often it needs drawing

  get speed() {
    let fastest = 0
    for (const item of this.items) {
      const isStill = ['waiting', 'aside'].includes(item.phase)
      const speed = isStill ? 0 : Math.max(Math.hypot(item.vx, item.vy), Math.abs(item.spin) * item.half)
      const atLeast = ['held', 'leaving'].includes(item.phase) ? 200 : 0
      fastest = Math.max(fastest, speed, atLeast)
    }
    return fastest
  }

  // Falling, held and thrown things need smooth pictures. Swaying along with the bunny does not.
  get picturesPerSecond() {
    const isFalling = i => i.phase === 'stacked' && !i.landed
    if (this.items.some(i => ['held', 'leaving'].includes(i.phase) || isFalling(i))) return 60
    const { speed } = this
    if (speed > 320) return 60
    if (speed > 70) return 30
    return speed > 20 || this.isWaiting ? 15 : 10
  }

  // ---- movement

  // Call after `bunny.step(dt)`.
  step(dt, bunny) {
    dt = Math.min(dt, 0.05)
    if (!(dt > 0)) return
    const head = bunny.D(0, -250)
    const left = bunny.D(-40, -246)
    const right = bunny.D(40, -246)
    const from = this.supportWas || head
    this.supportWas = head
    bunny.weight = this.weight
    bunny.loaded = !this.isEmpty
    if (this.isEmpty) return

    const headSlope = Math.atan2(right[1] - left[1], right[0] - left[0])
    const headSpeed = [(head[0] - from[0]) / dt, (head[1] - from[1]) / dt]
    const steps = Math.max(1, Math.ceil(dt * STEPS_PER_SECOND))
    const h = dt / steps
    for (let k = 1; k <= steps; k++) {
      this.clock += h
      // What the next thing lies on: first the head, then the thing below it.
      let support = {
        top: [mix(from[0], head[0], k / steps), mix(from[1], head[1], k / steps)],
        speed: headSpeed,
        lean: headSlope,
      }
      for (const item of this.items) support = this.moveItem(item, h, support, head, bunny)
      this.items = this.items.filter(i => !(i.phase === 'leaving' && i.age > LEAVING_SECONDS))
    }
  }

  // Moves one thing. Returns what the next one lies on.
  moveItem(item, h, support, head, bunny) {
    const { top } = support
    switch (item.phase) {
      case 'waiting':
        item.delay -= h
        if (item.delay <= 0) {
          item.phase = 'stacked'
          item.x = top[0] + item.offset * 3
          item.y = Math.min(-760, top[1] - 420)
          item.vx = 0
          item.vy = 500
        }
        return support

      case 'stacked':
        this.fall(item, h, support, bunny)
        if (!item.landed) return support
        item.x = clamp(item.x, head[0] - REACH, head[0] + REACH)       // leans a lot, never sideways off
        return {
          top: [
            item.x + Math.sin(item.angle * 0.6) * item.half,
            item.y - Math.cos(item.angle) * item.half,
          ],
          speed: [item.vx, item.vy],
          lean: clamp(item.angle * 0.6, -0.16, 0.16),
        }

      case 'held': {
        const { x, y } = item
        const share = Math.min(1, 26 * h)
        item.x += (item.goal[0] - x) * share
        item.y += (item.goal[1] - y) * share
        item.vx = (item.x - x) / h
        item.vy = (item.y - y) / h
        this.swing(item, h, clamp(item.vx * 0.0006, -0.6, 0.6))
        return support
      }

      case 'aside':
        item.age += h
        item.vx = item.vy = 0
        this.swing(item, h, 0.12 * Math.sin(item.age * 2.4))
        return support

      default:      // leaving
        item.age += h
        item.vy += 1500 * h
        item.x += item.vx * h
        item.y += item.vy * h
        item.angle += item.spin * h
        return support
    }
  }

  // Turns towards an angle, like a spring.
  swing(item, h, goal) {
    item.spin += (190 * (goal - item.angle) - 11 * item.spin) * h
    item.angle += item.spin * h
  }

  // Falls, lands and rests on what is below.
  fall(item, h, { top, speed, lean }, bunny) {
    item.vy += GRAVITY * h
    const depth = item.y + item.half - top[1]      // more than 0 when it touches
    if (depth > 0) {
      const impact = item.vy - speed[1]
      if (!item.landed) {
        item.landed = true
        this.shake(item, impact, bunny)
      }
      item.vy -= (5200 * Math.min(depth, 14) + 52 * impact) * h
    }
    if (depth > SINKS_IN) {
      item.y = top[1] - item.half + SINKS_IN
      item.vy = Math.min(item.vy, speed[1])
    }

    // Lying on something it follows it closely. In the air it only drifts towards it.
    const isNear = depth > -8
    const pull = isNear ? 210 : 40
    const drag = isNear ? 13 : 5
    const speedBelow = isNear ? speed[0] : 0
    item.vx += (pull * (top[0] + item.offset - item.x) - drag * (item.vx - speedBelow)) * h
    if (item.isBusy && isNear) {      // a hard-working app rattles
      item.vx += Math.sin(this.clock * 70) * 900 * h
      item.spin += Math.sin(this.clock * 61) * 9 * h
    }
    item.vy = Math.max(item.vy, -1100)
    item.x += item.vx * h
    item.y += item.vy * h
    const resting = item.tilt + lean * 0.8 - clamp(item.vx - speed[0], -300, 300) * 0.0007
    this.swing(item, h, isNear ? resting : item.tilt * 3)
  }

  // Everything below feels a landing, all the way down to the bunny.
  shake(landed, impact, bunny) {
    const push = Math.min(impact, 1400) * Math.min(1, landed.half / 60)
    this.items.forEach((item, n) => {
      if (item === landed || item.phase !== 'stacked' || !item.landed) return
      item.vy += push * 0.16
      item.spin += (n % 2 ? -1 : 1) * push * 0.0016
    })
    bunny.thud(push)
  }
}

Object.assign(root, { LoadedBunny, Pile })
})(typeof window === 'undefined' ? globalThis : window)
