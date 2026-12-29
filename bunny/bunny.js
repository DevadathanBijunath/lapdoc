// One bunny: springs for the body, a physical chain for each ear, hand-inked drawing.
// Only maths and simple shapes, so it can be ported to SwiftUI Canvas and Compose Canvas.
(function (root) {
'use strict'
const PI = Math.PI, clamp = (v, a, b) => Math.min(b, Math.max(a, v)), mix = (a, b, t) => a + (b - a) * t
const hash = n => { const s = Math.sin(n * 127.1 + 11.7) * 43758.5453; return s - Math.floor(s) }
const noise = (x, seed) => { const i = Math.floor(x), f = x - i, u = f * f * (3 - 2 * f); return mix(hash(i + seed * 57), hash(i + 1 + seed * 57), u) * 2 - 1 }

const LOOKS = {
  ink:   { name: 'Brush',  bg: '#CBDDD3', fur: '#FFFEFA', ear2: '#C88746', pink: '#EDA79C', line: '#29222B', shade: '#EFE7DA', cloth: '#D9584A', ice: '#7FB4CE', w: 7.5, boil: 1.5, shift: 0, passes: 1, floor: '#B4CBBF' },
  paper: { name: 'Paper',  bg: '#2E6656', fur: '#FBF6EA', ear2: '#D98E3F', pink: '#F0A69B', line: '#1F2B2A', shade: '#E6DCC8', cloth: '#E8604C', ice: '#8FC6DA', w: 0, boil: 0, shift: 0, passes: 0, floor: '#265749' },
  print: { name: 'Pencil', bg: '#F3EFE6', fur: '#FFFFFF', ear2: '#F2A33C', pink: '#F58E84', line: '#2B3C78', shade: '#D9E3EE', cloth: '#F0614F', ice: '#86C5DD', w: 3.6, boil: 2.1, shift: 7, passes: 2, floor: '#DAD8D6' },
}

// Rest pose for each mood. Ear angle: 0 is straight up, positive falls outwards.
const MOODS = {
  healthy:  { sy: 1,    ear: [.16, .10], bend: [.02, .13], limp: .05, lid: 0,   melt: 0,   mouth: 'cat',    breath: [.012, 3.2] },
  tired:    { sy: .96,  ear: [.7, 1.0], bend: [.2, .3], limp: .35, lid: .52, melt: .12, mouth: 'flat',   breath: [.018, 2.0] },
  sick:     { sy: .94,  ear: [1.55, 1.75], bend: [.3, .27], limp: .8,  lid: .22, melt: .2,  mouth: 'wobble', breath: [.016, 2.6] },
  verySick: { sy: .86,  ear: [1.75, 1.85], bend: [.17, .14], limp: 1.2, lid: .72, melt: .95, mouth: 'flat',   breath: [.03, 1.5] },
  sleeping: { sy: .88,  ear: [1.65, 1.8], bend: [.27, .24], limp: .7, lid: 1,   melt: .4,  mouth: 'small',  breath: [.035, 1.35] },
}
const SPRINGS = { // stiffness, damping
  sy: [260, 13], lean: [120, 10], rot: [190, 16], px: [90, 15], melt: [40, 11], lid: [420, 34], lookX: [70, 14], lookY: [70, 14],
  open: [300, 22], pawLx: [220, 18], pawLy: [220, 18], pawRx: [220, 18], pawRy: [220, 18], foot: [260, 16],
  earL: [60, 11], earR: [60, 11], bendL: [60, 11], bendR: [60, 11], squint: [260, 24], prop: [120, 12],
}
const BODY = [[3, -250], [56, -239], [101, -203], [131, -146], [150, -78], [139, -20], [66, 0], [-60, 0], [-141, -18], [-153, -76], [-133, -143], [-104, -201], [-55, -240]]
const N = 6, SEG = 27, EARW = [21, 27, 31, 31, 27, 19]

function smooth(p, closed, k = 7) {
  const out = [], n = p.length, at = i => closed ? p[(i + n) % n] : p[clamp(i, 0, n - 1)]
  for (let i = 0; i < (closed ? n : n - 1); i++) {
    const [a, b, c, d] = [at(i - 1), at(i), at(i + 1), at(i + 2)]
    for (let j = 0; j < k; j++) {
      const t = j / k, t2 = t * t, t3 = t2 * t
      out.push([0, 1].map(q => .5 * (2 * b[q] + (c[q] - a[q]) * t + (2 * a[q] - 5 * b[q] + 4 * c[q] - d[q]) * t2 + (3 * b[q] - a[q] - 3 * c[q] + d[q]) * t3)))
    }
  }
  if (!closed) out.push(p[n - 1])
  return out
}

// A line whose width changes along the way, as one filled shape. Stroking each short piece looks the same but takes many times longer.
function ribbon(c, p, width, col) {
  const left = [], right = [], n = p.length
  for (let i = 0; i < n; i++) {
    const a = p[Math.max(0, i - 1)], b = p[Math.min(n - 1, i + 1)], d = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, h = width(Math.max(1, i)) / 2, x = -(b[1] - a[1]) / d * h, y = (b[0] - a[0]) / d * h
    left.push([p[i][0] + x, p[i][1] + y]); right.push([p[i][0] - x, p[i][1] - y])
  }
  const cap = (i, from) => { const h = width(Math.max(1, i)) / 2, t = Math.atan2(from[1] - p[i][1], from[0] - p[i][0]); c.arc(p[i][0], p[i][1], h, t, t - PI, true) }
  c.fillStyle = col; c.beginPath(); left.forEach(q => c.lineTo(q[0], q[1])); cap(n - 1, left[n - 1]); for (let i = n - 1; i >= 0; i--) c.lineTo(right[i][0], right[i][1]); cap(0, right[0]); c.closePath(); c.fill()
}

class Bunny {
  constructor(o = {}) {
    this.look = o.look || 'print'; this.calm = !!o.calm; this.rand = o.rand || Math.random
    this.t = 0; this.py = 0; this.vy = 0; this.air = false; this.s = {}; this.bits = []
    for (const k in SPRINGS) this.s[k] = { v: k === 'sy' ? 1 : 0, vel: 0, to: k === 'sy' ? 1 : 0 }
    this.paws(); for (const k of ['pawLx', 'pawLy', 'pawRx', 'pawRy']) this.s[k].v = this.s[k].to
    this.ears = [-1, 1].map(side => ({ side, a: Array(N).fill(side * .2), w: Array(N).fill(0), root: null, rv: [0, 0] }))
    this.blinkAt = 1.5; this.blink = 0; this.nextIdle = 2; this.action = null; this.mood = null; this.held = null; this.gaze = null; this.bubble = 0
    this.setMood(o.mood || 'healthy', true)
  }
  paws(lx = -31, ly = -24, rx = 33, ry = -24) { const s = this.s; s.pawLx.to = lx; s.pawLy.to = ly; s.pawRx.to = rx; s.pawRy.to = ry }
  setMood(m, now) {
    if (!MOODS[m] || m === this.mood) return
    const worse = this.mood && MOODS[m].melt > MOODS[this.mood].melt
    this.mood = m; this.action = null; this.rest(); this.nextIdle = this.t + 1.6; this.bubble = 0
    if (now) { for (const k of ['sy', 'melt', 'lid', 'earL', 'earR', 'bendL', 'bendR']) this.s[k].v = this.s[k].to; this.s.prop.v = 1; for (const e of this.ears) for (let i = 0; i < N; i++) e.a[i] = this.earTarget(e, i) }
    else { this.s.prop.v = 0; this.s.sy.vel += worse ? -2.6 : 3; if (m === 'healthy') this.play('binky') }
    this.s.prop.to = 1
  }
  rest() {
    const m = MOODS[this.mood], s = this.s
    s.sy.to = m.sy; s.melt.to = m.melt; s.lid.to = m.lid; s.earL.to = m.ear[0]; s.earR.to = m.ear[1]; s.bendL.to = m.bend[0]; s.bendR.to = m.bend[1]
    s.lean.to = s.rot.to = s.px.to = s.open.to = s.foot.to = s.squint.to = s.lookX.to = s.lookY.to = 0; this.mouth = m.mouth; this.paws()
  }
  jump(v) { this.vy = -v; this.air = true }
  play(name) { if (ACTIONS[name]) { this.rest(); this.action = { f: ACTIONS[name], t: 0, name } } }
  poke() { this.play(this.mood === 'sleeping' ? 'stir' : this.mood === 'verySick' ? 'peek' : 'boop') }
  // Grab the top of the bunny and pull. dx, dy are in drawing units.
  pull(dx, dy) { this.held = [clamp(dx, -190, 190), clamp(dy, -190, 120)]; this.action = null }
  letGo() { if (!this.held) return; const p = this.held; this.held = null; this.rest(); if (p[1] < -90 && MOODS[this.mood].melt < .3) this.jump(260); this.nextIdle = this.t + 2 }

  earTarget(e, i) { const L = e.side < 0, s = this.s; return e.side * ((L ? s.earL.v : s.earR.v) + (L ? s.bendL.v : s.bendR.v) * i) }
  step(dt) { dt = Math.min(dt, .05); const n = Math.max(1, Math.ceil(dt * 240)); for (let i = 0; i < n; i++) this.tick(dt / n) }
  tick(dt) {
    this.t += dt; const s = this.s, m = MOODS[this.mood]
    if (this.held) {
      const [x, y] = this.held; s.sy.to = clamp(1 - y / 260, .55, 1.72); s.lean.to = x / 230; s.squint.to = clamp(Math.hypot(x, y) / 130, 0, 1); s.open.to = y < -110 ? .5 : 0
    } else if (this.action) {
      const a = this.action, was = a.t; a.t += dt
      if (a.f(this, a.t, q => was <= q && a.t > q, dt) === false && this.action === a) { this.action = null; this.rest(); this.nextIdle = this.t + 1.4 + this.rand() * 2.6 }
    } else if (!this.calm && this.t > this.nextIdle) {
      const list = IDLES[this.mood]; this.play(list[Math.floor(this.rand() * list.length)])
    }
    if (!this.held && !this.action && this.gaze) { s.lookX.to = this.gaze[0]; s.lookY.to = this.gaze[1] }
    for (const k in SPRINGS) { const q = s[k], [st, da] = SPRINGS[k]; q.vel += (st * (q.to - q.v) - da * q.vel) * dt; q.v += q.vel * dt }
    if (this.air) {
      this.vy += 3000 * dt; this.py += this.vy * dt
      if (this.py >= 0) { this.py = 0; this.air = false; s.sy.vel -= this.vy * .0062; this.puff(); this.vy = 0 }
    }
    // Ears: a chain of angular springs, dragged about by however the head moves.
    for (const e of this.ears) {
      const r = this.earRoot(e.side)
      if (e.root) {
        const v = [(r[0] - e.root[0]) / dt, (r[1] - e.root[1]) / dt], ax = clamp((v[0] - e.rv[0]) / dt, -9000, 9000), ay = clamp((v[1] - e.rv[1]) / dt, -9000, 9000)
        e.rv = v
        for (let i = 0; i < N; i++) {
          const a = e.a[i], soft = 1 - i * .1, k = 330 * soft, up = i ? e.a[i - 1] : a
          const drive = (-ax * Math.cos(a) - ay * Math.sin(a)) * (.011 + i * .0035)
          e.w[i] += (k * (this.earTarget(e, i) - a) + 260 * (up - a + (i ? this.earTarget(e, i) - this.earTarget(e, i - 1) : 0)) - (15 - i) * e.w[i] + drive * 4) * dt
        }
        for (let i = 0; i < N; i++) { const a = e.a[i] + e.w[i] * dt; e.a[i] = clamp(a, -3.5, 3.5); if (a !== e.a[i]) e.w[i] = 0
          if (i) { const rest = this.earTarget(e, i) - this.earTarget(e, i - 1), d = e.a[i] - e.a[i - 1] - rest, lim = .34; if (Math.abs(d) > lim) { e.a[i] = e.a[i - 1] + rest + Math.sign(d) * lim; e.w[i] = mix(e.w[i], e.w[i - 1], .5) } } }
      }
      e.root = r
    }
    this.blink = Math.max(0, this.blink - dt * 7.5)
    if (this.t > this.blinkAt) { this.blink = 1; this.blinkAt = this.t + (this.rand() < .2 ? .28 : 1.8 + this.rand() * 3.4) }
    if (this.mood === 'sleeping' && !this.action && !this.held) { const p = (this.t % 4.6) / 4.6; this.bubble = p < .8 ? .25 + .75 * Math.abs(Math.sin(this.t * 1.35)) * (.4 + p) : Math.max(0, this.bubble - dt * 9) } else this.bubble = 0
    for (const b of this.bits) { b.t += dt; b.x += b.vx * dt; b.y += b.vy * dt; b.vy += (b.g || 0) * dt; b.vx *= 1 - 2 * dt }
    this.bits = this.bits.filter(b => b.t < b.life)
  }
  puff() { if (this.calm) return; for (const d of [-1, 1]) for (let i = 0; i < 2; i++) this.bits.push({ kind: 'dust', x: d * (135 + i * 18), y: -6 - i * 9, vx: d * (150 + i * 70), vy: -40 - i * 30, r: 11 - i * 3, t: 0, life: .42 }) }
  // Bend a point of the resting drawing into the current pose.
  D(x, y) {
    const s = this.s, m = MOODS[this.mood], sy = clamp(s.sy.v + Math.sin(this.t * m.breath[1]) * m.breath[0], .4, 1.9), up = clamp(-y / 250, -.1, 1.2), melt = s.melt.v
    let X = x * Math.pow(sy, -.62) * (1 + melt * .3 * (1 - up * .75)), Y = y * sy * (1 - melt * .36)
    X += s.lean.v * 120 * Math.pow(Math.max(0, up), 1.35)
    const r = s.rot.v, cy = -105, c = Math.cos(r), n = Math.sin(r); Y -= cy;[X, Y] = [X * c - Y * n, X * n + Y * c]; Y += cy
    return [X + s.px.v, Y + this.py]
  }
  earRoot(side) { return this.D(side * 55 + (side > 0 ? 3 : 0), -214) }
  earChain(e) { // points along the ear
    const L = SEG * (e.side < 0 ? 1.03 : .98), out = [e.root || this.earRoot(e.side)]
    for (let i = 0; i < N; i++) { const [x, y] = out[i]; out.push([x + Math.sin(e.a[i]) * L, Math.min(-15 + Math.min(0, this.py), y - Math.cos(e.a[i]) * L)]) }
    return out
  }
  face(x, y, depth = 1) { return this.D(x + this.s.lookX.v * 15 * depth, y + this.s.lookY.v * 9 * depth) }

  draw(c, look = LOOKS[this.look]) {
    const s = this.s, frame = this.calm ? 0 : Math.floor(this.t * 7), L = look
    const wob = (p, i, seed) => L.boil ? [p[0] + noise(i * .23, seed + frame % 4 * 9) * L.boil, p[1] + noise(i * .23, seed + 40 + frame % 4 * 9) * L.boil] : p
    const fill = (p, col, sh = L.shift) => { c.fillStyle = col; c.beginPath(); p.forEach((q, i) => i ? c.lineTo(q[0] + sh, q[1] + sh * .6) : c.moveTo(q[0] + sh, q[1] + sh * .6)); c.closePath(); c.fill() }
    const ink = (p, seed, w = L.w, closed = false, col = L.line) => { // a pressed brush line, or a few pencil passes
      if (!w) return
      const q = closed ? p.concat([p[0], p[1]]) : p
      for (let k = 0; k < Math.max(1, L.passes); k++)
        ribbon(c, q.map((a, i) => wob(a, i, seed + k * 13)), i => { const end = closed ? 1 : Math.min(1, Math.min(i, q.length - i) / (q.length * .22) + .35)
          return Math.max(.8, w * end * (L.passes === 1 ? 1 + .38 * noise(i * .09, seed + 3) : .8 + .5 * noise(i * .3, seed + k))) }, col)
    }
    const shape = (pts, col, seed, o = {}) => { const q = smooth(pts, true, o.k || 5); fill(q, col, o.shift ?? L.shift); if (o.line !== false) ink(q, seed, o.w ?? L.w, true); return q }
    const oval = (x, y, rx, ry, r = 0) => Array.from({ length: 10 }, (_, i) => { const a = i / 10 * 2 * PI, X = Math.cos(a) * rx, Y = Math.sin(a) * ry; return [x + X * Math.cos(r) - Y * Math.sin(r), y + X * Math.sin(r) + Y * Math.cos(r)] })
    const thin = L.w ? L.w * .82 : 6, mood = this.mood, melt = s.melt.v
    // floor
    const h = clamp(1 + this.py / 260, .35, 1); c.fillStyle = L.floor; c.beginPath(); c.ellipse(s.px.v + 4, 7, 172 * h * (1 + melt * .28), 13 * h, 0, 0, 2 * PI); c.fill()
    // tail, feet
    const tl = this.D(148, -46); shape(oval(tl[0] + 6, tl[1], 25, 22), L.look === 'paper' ? L.shade : L.fur, 5)
    // body
    const body = smooth(BODY.map(p => this.D(p[0], p[1])), true, 7)
    fill(body, L.fur, 0)
    if (!L.w) { c.save(); c.beginPath(); body.forEach((p, i) => i ? c.lineTo(...p) : c.moveTo(...p)); c.clip(); const g = this.D(0, 6); c.fillStyle = L.shade; c.beginPath(); c.ellipse(g[0] + 26, g[1] + 6, 190 * (1 + melt * .3), 34, -.04, 0, 2 * PI); c.fill(); c.restore() }
    // caramel patch round one eye, running up into the ear
    c.save(); c.beginPath(); body.forEach((p, i) => i ? c.lineTo(...p) : c.moveTo(...p)); c.clip()
    fill(smooth([[36, -250], [32, -190], [27, -140], [40, -100], [76, -84], [112, -100], [128, -140], [150, -180], [110, -250]].map(p => this.face(p[0], p[1], .55)), true, 5), L.ear2); c.restore()
    ink(body, 1, L.w, true)
    // ears
    for (const e of this.ears) {
      const ch = this.earChain(e), l = [], r = [], il = [], ir = []
      for (let i = 0; i <= N; i++) {
        const a = ch[Math.max(0, i - 1)], b = ch[Math.min(N, i + 1)], d = Math.hypot(b[0] - a[0], b[1] - a[1]) || 1, nx = -(b[1] - a[1]) / d, ny = (b[0] - a[0]) / d, w = (EARW[i] ?? 0) * (e.side < 0 ? .97 : 1.03)
        if (i < N) { l.push([ch[i][0] + nx * w, ch[i][1] + ny * w]); r.push([ch[i][0] - nx * w, ch[i][1] - ny * w]) }
        if (i > 0 && i < N) { const q = w * (i === 1 ? .3 : .5), o = e.side * -4; il.push([ch[i][0] + nx * (q + o), ch[i][1] + ny * (q + o)]); ir.push([ch[i][0] - nx * (q - o), ch[i][1] - ny * (q - o)]) }
      }
      const tip = ch[N], out = smooth(l.concat([tip], r.reverse()), false, 6)
      const base = this.D(e.side * 55, -188); fill(out.concat([base]), e.side > 0 ? L.ear2 : L.fur, e.side > 0 ? L.shift * .6 : 0)
      const it = [mix(ch[N - 1][0], tip[0], .35), mix(ch[N - 1][1], tip[1], .35)]
      fill(smooth(il.concat([it], ir.reverse()), true, 4), L.pink, L.shift * .6)
      if (!L.w && e.side < 0) { } ink(out, 20 + e.side, L.w)
    }
    // feet
    for (const d of [-1, 1]) { const k = d > 0 ? s.foot.v : 0, f = this.D(d * 82 * (1 + melt * .12), -7), y = this.air ? f[1] + 12 : Math.min(f[1], -7); shape(oval(f[0] + (this.air ? d * 10 : 0), y - k * 26, 38, 16, d * (this.air ? .5 : .04) - k * .5), L.w ? L.fur : L.shade, 30 + d, { w: L.w * .9 }) }
    this.drawFace(c, L, { ink, fill, shape, oval, thin })
    // blanket, wrapped round like a burrito
    if (mood === 'sick') {
      const p = s.prop.v, P = (x, y) => { const q = this.D(x, y); return [q[0], q[1] + (1 - p) * 90 * (y < -30 ? 1 : 0)] }
      shape([P(-146, -112), P(-96, -84), P(-30, -64), P(34, -62), P(98, -80), P(144, -112), P(172, -62), P(168, -8), P(60, 6), P(-60, 6), P(-168, -8), P(-172, -60)], L.cloth, 50)
      const fold = smooth([P(-140, -96), P(-60, -58), P(28, -30), P(74, 3)], false, 7); L.w ? ink(fold, 52, L.w * .8) : this.line(c, fold, 5, '#C44A38')
      for (const [x, y] of [[-112, -44], [-58, -20], [70, -36], [118, -54], [122, -18], [-10, -10]]) { const q = P(x, y); c.fillStyle = L.fur; c.beginPath(); c.arc(q[0], q[1], 5, 0, 7); c.fill() }
    }
    // front paws
    if (mood !== 'sick') for (const d of [-1, 1]) { const a = d < 0 ? 'L' : 'R', p = this.D(s['paw' + a + 'x'].v, s['paw' + a + 'y'].v)
      if (this.action && this.action.name === 'wave' && d > 0 && p[1] < -70) { // a short arm that grows out of the body
        const sh = this.D(106, -58), arm = smooth([sh, [mix(sh[0], p[0], .6) + 6, mix(sh[1], p[1], .45)], p], false, 9)
        if (L.w) this.line(c, arm, 30 + L.w * 1.9, L.line); this.line(c, arm, 30, L.w ? L.fur : '#fff')
        c.fillStyle = L.fur; c.beginPath(); c.arc(sh[0] - 6, sh[1] + 4, 23, 0, 7); c.fill()
      }
      shape(oval(p[0], p[1], 19, 15, d * .15), L.w ? L.fur : '#fff', 40 + d, { w: L.w * .85 }) }
    // ice bag
    if (mood === 'verySick' && !this.loaded) { const p = s.prop.v, q = this.D(-6, -252), w = Math.sin(this.t * 1.5) * 1.5 + s.lean.vel * 5, y = q[1] - (1 - p) * 160
      shape([[q[0] - 52, y + 6], [q[0] - 40, y - 20], [q[0] - 14 + w, y - 34], [q[0] + 16 + w, y - 33], [q[0] + 44, y - 18], [q[0] + 54, y + 8], [q[0] + 10, y + 17]], L.ice, 60)
      shape(oval(q[0] + w * 1.6, y - 40, 15, 9), L.w ? L.fur : '#DDF0F6', 61, { w: L.w * .8 }) }
    for (const b of this.bits) { const a = 1 - b.t / b.life; c.globalAlpha = Math.min(1, a * 1.6)
      if (b.kind === 'dust') { c.fillStyle = L.w ? L.fur : L.shade; c.beginPath(); c.arc(b.x + s.px.v, b.y, b.r * (.6 + b.t * 2.2), 0, 7); c.fill() }
      if (b.kind === 'line') { c.strokeStyle = L.w ? L.line : L.fur; c.lineWidth = thin; c.lineCap = 'round'; const d = Math.hypot(b.vx, b.vy) || 1; c.beginPath(); c.moveTo(b.x, b.y); c.lineTo(b.x + b.vx / d * 24 * a, b.y + b.vy / d * 24 * a); c.stroke() }
      c.globalAlpha = 1 }
  }
  drawFace(c, L, { ink, fill, shape, oval, thin }) {
    const s = this.s, lid = clamp(Math.max(s.lid.v, this.blink), 0, 1), sq = clamp(s.squint.v, 0, 1), ew = L.w ? 12.5 : 13.5, eh = L.w ? 16.5 : 17.5
    for (const d of [-1, 1]) {
      const p = this.face(d * 63, -113)
      if (sq > .5) { const k = 15 * d; ink(smooth([[p[0] + k, p[1] - 11], [p[0] - k * .6, p[1]], [p[0] + k, p[1] + 9]], false, 5), 70 + d, thin); if (!L.w) this.line(c, [[p[0] + k, p[1] - 11], [p[0] - k * .6, p[1]], [p[0] + k, p[1] + 9]], thin, L.line) }
      else if (lid > .85) { const q = smooth([[p[0] - 15, p[1] + 1], [p[0], p[1] + 9], [p[0] + 15, p[1] + 1]], false, 5); L.w ? ink(q, 72 + d, thin) : this.line(c, q, thin, L.line) }
      else {
        c.save(); c.beginPath(); c.rect(p[0] - 40, p[1] - eh + lid * eh * 1.7, 80, 60); c.clip(); c.fillStyle = L.line; c.beginPath(); c.ellipse(p[0], p[1], ew, eh, d * .06, 0, 7); c.fill(); c.fillStyle = L.fur; c.beginPath(); c.ellipse(p[0] - 4, p[1] - 6 + lid * 8, 3.6, 4.4, -.4, 0, 7); c.fill(); c.restore()
        if (lid > .2) { const y = p[1] - eh + lid * eh * 1.7, sad = { sick: 7, verySick: 5, tired: 2.5 }[this.mood] || 0, q = [[p[0] - 17, y + sad * -d], [p[0] + 17, y + sad * d]]; L.w ? ink(smooth(q, false, 8), 74 + d, thin) : this.line(c, q, thin, L.line) }
      }
      // cheeks: two quick strokes, not a blush airbrush
      const q = this.face(d * 100, -86, .8); c.strokeStyle = L.pink; c.lineWidth = L.w ? 6 : 7; c.lineCap = 'round'
      for (const k of [-1, 1]) { c.beginPath(); c.moveTo(q[0] + k * 7 + 4, q[1] - 6); c.lineTo(q[0] + k * 7 - 3, q[1] + 7); c.stroke() }
    }
    const tw = this.calm || this.mood === 'verySick' ? 0 : Math.max(0, Math.sin(this.t * 1.1)) * Math.sin(this.t * 21) * 2.1 + (this.twitch || 0)
    const n = this.face(0, -99 - tw * .5, 1.35), o = clamp(s.open.v, 0, 1.2)
    const nose = smooth([[n[0] - 9, n[1] - 5 - tw], [n[0], n[1] - 7], [n[0] + 9, n[1] - 5 - tw], [n[0] + 1, n[1] + 5]], true, 4)
    const my = n[1] + 14, line = (q, sd) => { const z = smooth(q, false, 6); L.w ? ink(z, sd, thin * .9) : this.line(c, z, thin * .9, L.line) }
    if (o > .12) { const w = 13 + o * 5, g = o * 30; const q = smooth([[n[0] - w, my], [n[0], my - 3], [n[0] + w, my], [n[0] + w * .72, my + g * .75], [n[0], my + g], [n[0] - w * .72, my + g * .75]], true, 5); fill(q, L.line, 0); c.save(); c.beginPath(); q.forEach((p, i) => i ? c.lineTo(...p) : c.moveTo(...p)); c.clip(); c.fillStyle = L.pink; c.beginPath(); c.ellipse(n[0], my + g * .95, w * .7, g * .42, 0, 0, 7); c.fill(); if (this.mouth !== 'yawn' && o > .4) { c.fillStyle = '#fff'; c.fillRect(n[0] - 5.5, my - 5, 11, 12) } c.restore() }
    else if (this.mouth === 'cat') { line([[n[0], n[1] + 5], [n[0] - 3, my + 1], [n[0] - 12, my + 3], [n[0] - 18, my - 3]], 80); line([[n[0], n[1] + 5], [n[0] + 3, my + 1], [n[0] + 12, my + 3], [n[0] + 18, my - 4]], 81) }
    else if (this.mouth === 'wobble') line([[n[0] - 17, my + 5], [n[0] - 9, my], [n[0] - 1, my + 5], [n[0] + 8, my], [n[0] + 16, my + 4]], 82)
    else if (this.mouth === 'small') line([[n[0] - 6, my], [n[0], my + 3], [n[0] + 6, my]], 83)
    else line([[n[0] - 11, my + 3], [n[0], my + 1], [n[0] + 11, my + 4]], 84)
    fill(nose, L.pink, 0); if (L.w) ink(nose, 85, thin * .6, true)
    if (this.bubble > .05) { const r = 27 * this.bubble; c.globalAlpha = .75; c.fillStyle = L.ice; c.beginPath(); c.ellipse(n[0] + 14 + r * .8, n[1] + r * .3, r, r * .94, 0, 0, 7); c.fill(); c.globalAlpha = 1; if (L.w) ink(smooth(oval(n[0] + 14 + r * .8, n[1] + r * .3, r, r * .94), true, 4), 86, thin * .6, true) }
  }
  line(c, p, w, col) { c.strokeStyle = col; c.lineWidth = w; c.lineCap = c.lineJoin = 'round'; c.beginPath(); p.forEach((q, i) => i ? c.lineTo(...q) : c.moveTo(...q)); c.stroke() }
}

// f(bunny, time, at, dt): at(t) is true once, when t passes. Return false when finished.
const ACTIONS = {
  binky(b, t, at) { // the happy twisting jump real rabbits do
    const s = b.s
    if (at(0)) { s.sy.to = .66; s.earL.to = s.earR.to = .5; s.lookY.to = .5 }
    if (at(.24)) { s.sy.to = 1.16; b.jump(860); b.mouth = 'cat'; s.open.to = 1; s.rot.to = .5; s.lean.to = .3; b.paws(-66, -70, 70, -78) }
    if (at(.46)) { s.rot.to = -.36; s.lean.to = -.35 }
    if (at(.66)) { s.rot.to = 0; s.lean.to = 0; s.sy.to = 1 }
    if (at(.95)) { s.sy.to = .8 } if (at(1.08)) { s.sy.to = 1.06; b.jump(430); b.paws() } if (at(1.4)) { s.sy.to = 1; s.open.to = 0 }
    return t < 2
  },
  hop(b, t, at) { const s = b.s, d = b.hopDir = at(0) ? (b.rand() < .5 ? -1 : 1) : b.hopDir
    for (const [q, x] of [[0, 46], [.62, 0]]) { if (at(q)) { s.sy.to = .8; s.lookX.to = q ? -d : d } if (at(q + .14)) { b.jump(400); s.sy.to = 1.06; s.px.to = d * x; s.lean.to = (q ? -d : d) * .14 } if (at(q + .42)) { s.sy.to = 1; s.lean.to = 0 } }
    return t < 1.6 },
  look(b, t, at) { const s = b.s; if (at(0)) { s.lookX.to = -1; s.lookY.to = -.4; s.earL.to -= .1; s.bendR.to += .05 } if (at(.9)) { s.lookX.to = 1; s.lookY.to = -.1; s.lean.to = .08 } if (at(1.7)) { s.lookX.to = .2; s.lean.to = 0 } return t < 2.1 },
  earFlick(b, t, at) { if (at(0)) b.ears[0].w[1] -= 26; if (at(.16)) b.ears[0].w[2] += 24; if (at(.5)) { b.ears[1].w[2] += 22; b.blink = 1 } return t < 1.1 },
  groom(b, t, at) { // wash the ear with both paws
    const s = b.s; if (at(0)) { s.lean.to = -.2; s.earL.to = 1.95; s.bendL.to = .2; s.lookX.to = -1; s.lookY.to = .5 } if (at(.35)) s.lid.to = 1
    if (t > .35 && t < 2) { const k = Math.sin((t - .35) * 13) * 15; b.paws(-124, -92 + k, -92, -80 + k); s.lookY.to = .5 + k * .02 } if (at(2)) { b.rest(); s.lean.to = .05 } return t < 2.4 },
  thump(b, t, at) { const s = b.s; for (const q of [0, .3, .6]) { if (at(q)) s.foot.to = 1; if (at(q + .13)) { s.foot.to = 0; s.sy.vel -= .5 } } if (at(0)) { s.lookY.to = -.2; s.squint.to = 0 } return t < 1.2 },
  boop(b, t, at) { const s = b.s; if (at(0)) { s.sy.to = .74; s.squint.to = 1; s.earL.to += .35; s.earR.to += .35 } if (at(.2)) { s.sy.to = 1.1; b.jump(b.mood === 'healthy' ? 420 : 170) } if (at(.42)) { b.rest(); s.sy.to = 1; s.open.to = b.mood === 'healthy' ? .7 : 0 } if (at(1)) b.rest(); return t < 1.3 },
  wave(b, t, at) { const s = b.s; if (at(0)) { s.lean.to = -.12; s.open.to = .7 } if (t < 1.5) b.paws(-31, -24, 158 + Math.sin(t * 16) * 13, -132); else b.paws(); if (at(1.5)) b.rest(); return t < 1.9 },
  yawn(b, t, at) { const s = b.s; if (at(0)) { b.mouth = 'yawn'; s.lid.to = .8; s.sy.to = 1.02 } if (at(.4)) { s.open.to = 1.15; s.lid.to = 1; s.sy.to = 1.14; s.earL.to += .5; s.earR.to += .4; b.paws(-31, -24, 24, -74) } if (at(1.6)) { b.rest(); s.sy.to = .88 } if (at(1.8)) b.rest(); return t < 2.3 },
  nod(b, t, at) { const s = b.s; if (t < 1.7) { s.lid.to = mix(.55, 1, clamp(t / 1.2, 0, 1)); s.lean.to = .3 * clamp(t / 1.7, 0, 1); s.lookY.to = 1.3 * clamp(t / 1.7, 0, 1) } if (at(1.75)) { b.rest(); s.sy.vel += 4; s.lid.to = 0; b.ears[0].w[3] -= 15; b.ears[1].w[3] += 15 } if (at(2.5)) s.lookX.to = -.8; if (at(3)) { s.lookX.to = 0; s.lid.to = .52 } return t < 3.4 },
  sneeze(b, t, at) { const s = b.s
    if (at(0)) { s.lookY.to = -.8; s.sy.to = 1.04; s.lid.to = .5 } if (at(.45)) { s.sy.to = 1; } if (at(.7)) { s.sy.to = 1.16; s.lookY.to = -1.5; s.open.to = .5; s.lid.to = 1; s.lean.to = -.12 }
    if (at(1.1)) { s.sy.to = .62; s.squint.to = 1; s.open.to = .3; s.lookY.to = 1.6; s.lean.to = .18; const n = b.face(0, -92, 1.35); for (let i = 0; i < 7; i++) { const a = PI * (.12 + i * .127); b.bits.push({ kind: 'line', x: n[0] + Math.cos(a) * 60, y: n[1] + 34 + Math.sin(a) * 22, vx: Math.cos(a) * 420, vy: Math.sin(a) * 160, t: 0, life: .36 }) } }
    if (at(1.28)) { b.rest(); s.sy.to = 1.02; b.twitch = 2 } if (at(1.8)) { b.rest(); b.twitch = 0; s.lid.to = .5 } return t < 2.4 },
  shiver(b, t) { b.s.px.to = t < 1.1 ? Math.sin(t * 62) * 5 : 0; b.s.squint.to = t < 1.1 ? .7 : 0; return t < 1.4 },
  peek(b, t, at) { const s = b.s; if (at(0)) { s.lid.to = .15; s.lookY.to = -.6; s.sy.to = .95; s.earL.to -= .25 } if (at(.8)) s.lookX.to = .7; if (at(1.5)) { b.rest(); s.sy.vel -= 1.2 } return t < 2 },
  sigh(b, t, at) { const s = b.s; if (at(0)) s.sy.to = 1.02; if (at(.8)) { s.sy.to = .78; s.open.to = .25 } if (at(1.5)) b.rest(); return t < 2.2 },
  stir(b, t, at) { const s = b.s; if (at(0)) { s.sy.vel += 1.6; b.ears[0].w[2] -= 20 } if (at(.3)) s.lookX.to = -.7; if (at(1.1)) s.lookX.to = 0; return t < 1.6 },
  dream(b, t, at) { for (const q of [0, .22, .44]) if (at(q)) { b.s.foot.to = .5 } else if (at(q + .11)) b.s.foot.to = 0; if (at(.3)) b.ears[1].w[3] += 16; return t < 1.2 },
}
const IDLES = { healthy: ['look', 'earFlick', 'groom', 'hop', 'binky', 'thump', 'wave'], tired: ['yawn', 'nod', 'nod', 'earFlick'], sick: ['sneeze', 'shiver', 'look'], verySick: ['sigh', 'peek'], sleeping: ['dream', 'stir'] }
Object.assign(root, { BUNNY_TOOLS: { clamp, mix, noise, smooth, ribbon }, Bunny, BUNNY_LOOKS: LOOKS, BUNNY_MOODS: MOODS, BUNNY_ACTIONS: ACTIONS })
})(typeof window === 'undefined' ? globalThis : window)
