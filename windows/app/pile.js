// Things that fall on the bunny's head and stay there, swaying, and the bunny that feels them.
// A port of Sources/BunnyMotion/Pile.swift. Same units as the bunny; y grows downwards.
(function (root) {
'use strict'
const { Bunny, BUNNY_TOOLS: { clamp, mix, noise } } = root
const VISIBLE = { sy: 250, lean: 120, rot: 150, px: 1, melt: 100, lid: 30, lookX: 15, lookY: 9, open: 30, pawLx: 1, pawLy: 1, pawRx: 1, pawRy: 1, foot: 26, earL: 60, earR: 60, bendL: 60, bendR: 60, squint: 15, prop: 90 }

// The original bunny plus a weight on its head: it sinks under it and its ears get pushed out.
class LoadedBunny extends Bunny {
  constructor(o) { super(o); this.weight = 0; this.sink = 0; this.sinkV = 0; this.onlyIdle = null }
  setMood(m, now, joy = true) { super.setMood(m, now); if (!joy && this.action && this.action.name === 'binky') { this.action = null; this.rest() } }
  play(name) { if (this.idling && this.onlyIdle) name = this.onlyIdle; else if (this.idling && this.weight > 0 && ['binky', 'groom', 'wave'].includes(name)) name = 'look'; super.play(name) }
  lookAhead() { if (!this.action && !this.held) this.s.lookX.to = this.s.lookY.to = 0 }
  stayStill() { this.nextIdle = this.blinkAt = this.t + 5 }
  thud(speed) { this.sinkV += speed * 0.0075; if (speed > 300) this.blink = 1 }
  earTarget(e, i) {
    const s = this.s, L = e.side < 0, out = L ? s.earL.v : s.earR.v, pushed = mix(out, Math.max(out, 1.35), clamp((this.sink || 0) * 2, 0, 1))
    return e.side * (pushed + (L ? s.bendL.v : s.bendR.v) * i)
  }
  tick(dt) {
    this.idling = !this.action && !this.held && this.t + dt > this.nextIdle
    super.tick(dt)
    this.idling = false
    if (this.weight > 0 || Math.abs(this.sink) + Math.abs(this.sinkV) > 1e-4) { this.sinkV += (230 * (this.weight - this.sink) - 13 * this.sinkV) * dt; this.sink += this.sinkV * dt }
  }
  D(x, y) {
    if (!this.sink) return super.D(x, y)
    const q = this.s.sy, was = q.v
    q.v = was - this.sink * 0.2
    const p = super.D(x, y)
    q.v = was
    return p
  }
  // How often it needs drawing. An app about slow PCs must not slow one down.
  get picturesPerSecond() {
    const parts = Object.keys(VISIBLE).reduce((m, k) => Math.max(m, Math.abs(this.s[k].vel) * VISIBLE[k]), 0)
    const fastest = Math.max(parts, ...this.ears.map(e => Math.max(...e.w.map(Math.abs)) * 25)), name = this.action && this.action.name
    if (this.held || this.air || ['binky', 'hop', 'boop'].includes(name) || fastest > 160) return 60
    if (this.blink > 0 || this.bits.length || fastest > 45) return 30
    return this.action || fastest > 6 ? 15 : 10       // slow movements look the same with fewer pictures
  }
}

class Pile {
  constructor() { this.items = []; this.supportWas = null; this.clock = 0 }
  // Area follows the share of the PC it takes, within sizes that can be seen and still fit.
  static half(share) { return clamp(72 * Math.sqrt(share / 0.4), 27, 72) }
  static sizeOf(load, leads) { return load.kind === 'disk' ? (leads ? 64 : 42) : Pile.half(load.share) }      // a full disk isn't a share of memory, so it has one size
  get isEmpty() { return !this.items.length }
  get isWaiting() { return this.items.some(i => i.phase === 'waiting') }
  get weight() { return Math.min(1, this.items.reduce((s, i) => s + (i.phase === 'stacked' && i.landed ? i.share : 0), 0) / 0.6) }
  static alpha(i) { return i.phase === 'leaving' ? Math.max(0, 1 - i.age / 0.6) : 1 }

  // Biggest first, so it lands at the bottom.
  drop(things, after) {
    this.supportWas = null
    this.items = things.map((t, i) => {
      const side = i % 2 ? -1 : 1, offset = i ? side * (8 + 9 * Math.abs(noise(i * 1.7, 3))) : 0
      return { id: t.id, half: t.half, share: t.share, isBusy: t.isBusy, phase: 'waiting', age: 0, landed: false, x: offset * 3, y: -900, vx: 0, vy: 0, angle: side * 0.6, spin: 0,
        offset, tilt: side * (0.07 + 0.09 * Math.abs(noise(i * 2.3, 8))), delay: after + i * 0.34, goal: [0, 0] }
    })
  }
  clear() { this.items = [] }
  get(id) { return this.items.find(i => i.id === id) }
  hit(x, y) { const on = this.items.filter(i => i.phase === 'stacked' && i.landed && Math.abs(x - i.x) < i.half + 3 && Math.abs(y - i.y) < i.half + 3); return on.length ? on[on.length - 1].id : null }
  hold(id, x, y) { const i = this.get(id); if (i) { i.phase = 'held'; i.goal = [x, y] } }
  // Lets go. True when it was pulled clear of the pile; it then hangs there until `putBack` or `remove`.
  release(id) {
    const i = this.get(id)
    if (!i || i.phase !== 'held') return false
    if (Math.abs(i.goal[0]) > i.half + 95) { i.phase = 'aside'; return true }
    this.putBack(id)
    return false
  }
  putBack(id) {
    const i = this.get(id)
    if (!i || !['held', 'aside'].includes(i.phase)) return
    this.items = this.items.filter(j => j !== i)
    const top = Math.min(...this.items.filter(j => j.phase === 'stacked').map(j => j.y - j.half), -250)
    Object.assign(i, { phase: 'stacked', landed: false, vx: 0, vy: 0, y: Math.min(i.y, top - i.half - 60) })
    this.items.push(i)
  }
  remove(id) { const i = this.get(id); if (i) { const d = i.x < 0 ? -1 : 1; Object.assign(i, { phase: 'leaving', age: 0, vx: 260 * d, vy: -620, spin: 7 * d }) } }
  get speed() { return this.items.reduce((s, i) => Math.max(s, ['waiting', 'aside'].includes(i.phase) ? 0 : Math.max(Math.hypot(i.vx, i.vy), Math.abs(i.spin) * i.half), ['held', 'leaving'].includes(i.phase) ? 200 : 0), 0) }

  // Falling, held and thrown things need smooth pictures. Swaying along with the bunny does not.
  get picturesPerSecond() {
    if (this.items.some(i => ['held', 'leaving'].includes(i.phase) || (i.phase === 'stacked' && !i.landed))) return 60
    const v = this.speed
    return v > 320 ? 60 : v > 70 ? 30 : v > 20 || this.isWaiting ? 15 : 10
  }

  // Call after `bunny.step(dt)`.
  step(dt, bunny) {
    dt = Math.min(dt, 0.05)
    if (!(dt > 0)) return
    const head = bunny.D(0, -250), l = bunny.D(-40, -246), r = bunny.D(40, -246), from = this.supportWas || head
    this.supportWas = head
    bunny.weight = this.weight; bunny.loaded = !this.isEmpty
    if (this.isEmpty) return
    const n = Math.max(1, Math.ceil(dt * 240)), h = dt / n, slope = Math.atan2(r[1] - l[1], r[0] - l[0]), headV = [(head[0] - from[0]) / dt, (head[1] - from[1]) / dt]
    for (let k = 1; k <= n; k++) {
      this.clock += h
      let top = [mix(from[0], head[0], k / n), mix(from[1], head[1], k / n)], topV = headV, lean = slope
      for (const i of this.items) {
        if (i.phase === 'waiting') {
          i.delay -= h
          if (i.delay <= 0) Object.assign(i, { phase: 'stacked', x: top[0] + i.offset * 3, y: Math.min(-760, top[1] - 420), vx: 0, vy: 500 })
        } else if (i.phase === 'stacked') {
          this.fall(i, h, top, topV, lean, bunny)
          if (i.landed) {
            i.x = clamp(i.x, head[0] - 190, head[0] + 190)       // leans a lot, never sideways off
            top = [i.x + Math.sin(i.angle * 0.6) * i.half, i.y - Math.cos(i.angle) * i.half]; topV = [i.vx, i.vy]; lean = clamp(i.angle * 0.6, -0.16, 0.16)
          }
        } else if (i.phase === 'held') {
          const x = i.x, y = i.y, f = Math.min(1, 26 * h)
          i.x += (i.goal[0] - x) * f; i.y += (i.goal[1] - y) * f; i.vx = (i.x - x) / h; i.vy = (i.y - y) / h
          this.swing(i, h, clamp(i.vx * 0.0006, -0.6, 0.6))
        } else if (i.phase === 'aside') { i.age += h; i.vx = i.vy = 0; this.swing(i, h, 0.12 * Math.sin(i.age * 2.4)) }
        else { i.age += h; i.vy += 1500 * h; i.x += i.vx * h; i.y += i.vy * h; i.angle += i.spin * h }
      }
      this.items = this.items.filter(i => !(i.phase === 'leaving' && i.age > 0.6))
    }
  }
  swing(i, h, goal) { i.spin += (190 * (goal - i.angle) - 11 * i.spin) * h; i.angle += i.spin * h }
  fall(i, h, top, topV, lean, bunny) {
    i.vy += 2600 * h
    const deep = i.y + i.half - top[1]
    if (deep > 0) {
      const hit = i.vy - topV[1]
      if (!i.landed) {
        i.landed = true
        const push = Math.min(hit, 1400) * Math.min(1, i.half / 60)       // what it lands on feels it, all the way down
        this.items.forEach((j, n) => { if (j !== i && j.phase === 'stacked' && j.landed) { j.vy += push * 0.16; j.spin += (n % 2 ? -1 : 1) * push * 0.0016 } })
        bunny.thud(push)
      }
      i.vy -= (5200 * Math.min(deep, 14) + 52 * hit) * h
    }
    if (deep > 26) { i.y = top[1] - i.half + 26; i.vy = Math.min(i.vy, topV[1]) }
    const near = deep > -8
    i.vx += ((near ? 210 : 40) * (top[0] + i.offset - i.x) - (near ? 13 : 5) * (i.vx - (near ? topV[0] : 0))) * h
    if (i.isBusy && near) { i.vx += Math.sin(this.clock * 70) * 900 * h; i.spin += Math.sin(this.clock * 61) * 9 * h }      // a hard-working app rattles
    i.vy = Math.max(i.vy, -1100)
    i.x += i.vx * h; i.y += i.vy * h
    this.swing(i, h, near ? i.tilt + lean * 0.8 - clamp(i.vx - topV[0], -300, 300) * 0.0007 : i.tilt * 3)
  }
}
Object.assign(root, { LoadedBunny, Pile })
})(typeof window === 'undefined' ? globalThis : window)
