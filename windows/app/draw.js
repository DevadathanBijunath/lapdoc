// Everything drawn except the bunny itself: the things on its head, the sky, the live graphs and the card.
(function (root) {
'use strict'
const { clamp, noise, smooth, ribbon } = BUNNY_TOOLS, LINE = '#2B3C78', INK = '#1E2B5C', CARAMEL = '#F2A33C', PINK = '#F58E84', ICE = '#86C5DD'
const LOOK = { ...BUNNY_LOOKS.print, floor: 'rgba(30,43,92,.14)' }
const SCENES = { night: ['#24326c', '#1b2758'], day: ['#bbd8f4', '#9cc5ea'], fever: ['#f9cfc0', '#f2b09f'], fog: ['#d5dbea', '#bec8de'] }

// A few passes of a blue pencil that wobbles a little, like the bunny's own outline.
function pencil(c, p, seed, { w = 3.6, closed = false, frame = 0, col = LINE, boil = 2.1 } = {}) {
  const q = closed ? p.concat([p[0], p[1]]) : p, wob = (a, i, s) => [a[0] + noise(i * .23, s + frame % 4 * 9) * boil, a[1] + noise(i * .23, s + 40 + frame % 4 * 9) * boil]
  for (let k = 0; k < 2; k++) ribbon(c, q.map((a, i) => wob(a, i, seed + k * 13)), i => Math.max(.8, w * (closed ? 1 : Math.min(1, Math.min(i, q.length - i) / (q.length * .22) + .35)) * (.8 + .5 * noise(i * .3, seed + k))), col)
}
const square = (c, h) => { c.beginPath(); c.roundRect(-h, -h, h * 2, h * 2, h * .46) }
const edge = h => { const k = h * .8, m = h * .985; return smooth([[-k * .6, -m], [k * .6, -m], [k, -k * 1.1], [m, -k * .6], [m, k * .6], [k, k * 1.1], [k * .6, m], [-k * .6, m], [-k, k * 1.1], [-m, k * .6], [-m, -k * .6], [-k, -k * 1.1]], true, 5) }

const icons = new Map()       // id -> picture, or null when there is none
function addIcon(id, url) { if (icons.get(id)) return Promise.resolve(); icons.set(id, null); if (!url) return Promise.resolve(); const i = new Image(); i.src = url; return i.decode().then(() => { icons.set(id, i); baked.clear() }, () => {}) }

function sticker(c, l, h, frame, seed) {
  c.save(); c.translate(5, 5); square(c, h); c.fillStyle = 'rgba(43,60,120,.22)'; c.fill(); c.restore()
  const line = (p, s, w) => pencil(c, smooth(p, false, 7), s, { w, frame }), icon = icons.get(l.id)
  square(c, h)
  if (l.kind === 'app') {
    c.fillStyle = '#fff'; c.fill()
    if (icon) { const s = h * 1.52; c.imageSmoothingQuality = 'high'; c.drawImage(icon, -s / 2, -s / 2, s, s) }
    else { c.fillStyle = LINE; c.font = `700 ${h * 1.05}px "Segoe UI Variable Display", "Segoe UI", system-ui`; c.textAlign = 'center'; c.textBaseline = 'middle'; c.fillText(l.name.trim()[0] || '?', 0, h * .06) }
  } else if (l.kind === 'disk') {     // a drawer so full that paper sticks out
    c.fillStyle = ICE; c.fill()
    for (const [x, t] of [[-.45, -.1], [.02, .06], [.42, .14]]) { c.save(); c.translate(h * x, -h * .42); c.rotate(t); const a = h * .24, b = h * .4; c.fillStyle = '#fff'; c.fillRect(-a, -b, a * 2, b * 2); line([[-a, b], [-a, -b]], 171, 2.2); line([[-a, -b], [a, -b]], 172, 2.2); line([[a, -b], [a, b]], 173, 2.2); c.restore() }
    c.save(); square(c, h); c.clip(); c.fillStyle = ICE; c.fillRect(-h, -h * .05, h * 2, h * 1.1); c.restore()
    line([[-h * .97, -h * .05], [0, -h * .02], [h * .97, -h * .05]], 174, 3); line([[-h * .25, h * .42], [0, h * .5], [h * .25, h * .42]], 175, 3)
  } else {                            // a program without a window comes in a cardboard box
    c.fillStyle = CARAMEL; c.fill(); c.fillStyle = 'rgba(255,255,255,.75)'; c.fillRect(-h * .16, -h, h * .32, h * .8)
    line([[-h * .95, -h * .28], [0, -h * .24], [h * .95, -h * .29]], 160, 2.6); line([[-h * .6, h * .35], [-h * .42, h * .5], [-h * .6, h * .65]], 161, 2.6); line([[-h * .28, h * .66], [h * .1, h * .65]], 162, 2.6)
  }
  pencil(c, edge(h), seed, { closed: true, frame })
}
// Each sticker is drawn once for each of its four wobbles, then only moved and turned.
const baked = new Map()
function once(c, name, w, h, draw) {
  const m = c.getTransform(), k = Math.min(4, Math.hypot(m.a, m.b)), key = name + k.toFixed(3)
  let v = baked.get(key)
  if (!v) {
    if (baked.size > 80) baked.clear()
    v = document.createElement('canvas'); v.width = Math.ceil(w * k); v.height = Math.ceil(h * k)
    const g = v.getContext('2d', { willReadFrequently: true }); g.scale(k, k); draw(g); baked.set(key, v)
  }
  return [v, v.width / k, v.height / k]
}
function stamp(c, l, h, frame, seed) {
  const side = Math.ceil(h * 2 + 34), [v, w, t] = once(c, ['sticker', l.id, h, frame % 4].join(), side, side, g => { g.translate(side / 2, side / 2); sticker(g, l, h, frame, seed) })
  c.drawImage(v, -side / 2, -side / 2, w, t)
}
// `whole` gives a long name more lines instead of shortening it.
function label(c, l, x, y, whole) {
  if (whole && l.name.length > 17) return tallLabel(c, l, x, y)
  const name = l.name.length > 17 ? l.name.slice(0, 16) + '…' : l.name, [v, w, t] = once(c, ['label', name, l.amount].join(), 190, 48, g => {
    g.fillStyle = INK; g.font = '600 16.5px "Segoe UI Variable Text", "Segoe UI", system-ui'; g.fillText(name, 0, 18)
    g.font = '400 15px "Segoe UI Variable Text", "Segoe UI", system-ui'; g.globalAlpha = .85; g.fillText(l.amount, 0, 37) })
  const m = c.getTransform(), q = (a, b) => Math.round(a * m.a + b) / m.a - b / m.a      // whole pixels keep the letters sharp
  c.drawImage(v, q(x, m.e), q(y - 21, m.f), w, t)
}
function tallLabel(c, l, x, y) {
  const font = '600 16.5px "Segoe UI Variable Text", "Segoe UI", system-ui', lines = ['']
  c.save(); c.font = font
  for (const word of l.name.split(' ')) { const t = lines[lines.length - 1], n = t ? t + ' ' + word : word; if (t && c.measureText(n).width > 152) lines.push(word); else lines[lines.length - 1] = n }
  c.restore()
  const high = lines.length * 20 + 28, [v, w, t] = once(c, ['tall', l.name, l.amount].join(), 190, high, g => {
    g.fillStyle = INK; g.font = font; lines.forEach((s, i) => g.fillText(s, 0, 18 + i * 20, 188))
    g.font = '400 15px "Segoe UI Variable Text", "Segoe UI", system-ui'; g.globalAlpha = .85; g.fillText(l.amount, 0, 17 + lines.length * 20) })
  const m = c.getTransform(), q = (a, b) => Math.round(a * m.a + b) / m.a - b / m.a
  c.drawImage(v, q(x, m.e), q(y - high / 2 + 3, m.f), w, t)
}
function pile(c, p, loads, frame, named = true, whole = false) {
  const up = i => i.phase === 'stacked' ? 0 : 1       // what is in the hand goes in front of the rest
  p.items.map((i, n) => [i, n]).sort((a, z) => up(a[0]) - up(z[0])).forEach(([i, n]) => {
    const l = loads.get(i.id)
    if (!l || i.phase === 'waiting') return
    c.globalAlpha = Pile.alpha(i)
    if (named && i.landed && i.phase === 'stacked') {
      label(c, l, i.x + i.half * 1.08 + 12, i.y - (n ? 0 : i.half * .3), whole)
    }
    c.save(); c.translate(i.x, i.y); c.rotate(i.angle); stamp(c, l, i.half, frame, 110 + [...l.id].reduce((s, x) => (s * 31 + x.charCodeAt(0)) % 97, 7)); c.restore()
    c.globalAlpha = 1
  })
}

const STARS = [[.06, .16, 5], [.15, .34, 3], [.24, .12, 4], [.36, .27, 6], [.47, .09, 3], [.58, .2, 4], [.69, .1, 5], [.965, .3, 4], [.78, .13, 3], [.9, .72, 3], [.41, .49, 3], [.05, .53, 4]]
function night(c, w, h) {
  STARS.forEach(([x, y, r], i) => { for (const t of [.2, .2 + Math.PI / 2]) { const d = [Math.cos(t) * r, Math.sin(t) * r], p = [x * w, y * h]; pencil(c, smooth([[p[0] - d[0], p[1] - d[1]], p, [p[0] + d[0], p[1] + d[1]]], false, 4), 90 + i, { w: 2.2, col: 'rgba(255,255,255,.75)', boil: 1 }) } })
  const x = w * .87, y = h * .17                       // a moon with a bite out of it
  c.save(); c.beginPath(); c.rect(0, 0, w, h); c.ellipse(x - 19, y - 11, 31, 31, 0, 0, 7); c.clip('evenodd'); c.fillStyle = CARAMEL; c.beginPath(); c.ellipse(x, y, 34, 34, 0, 0, 7); c.fill(); c.restore()
}

// The pencil draws the readings as they come in, one reading behind so that it can move smoothly.
function graph(c, w, h, values, total, part, clock, seed) {
  const low = h - 6, high = 58, step = (w - 34) / total
  c.clearRect(0, 0, w, h); c.strokeStyle = 'rgba(30,43,92,.3)'; c.lineWidth = 1.5; c.lineCap = 'round'; c.setLineDash([1, 6]); c.beginPath(); c.moveTo(0, low + 4); c.lineTo(w, low + 4); c.stroke(); c.setLineDash([])
  if (values.length < 2) return
  const p = values.map((v, i) => [i * step + 2, low - clamp(v, 0, 1) * (low - high)]), e = p.length - 1, k = clamp(part, 0, 1)
  p[e] = [p[e - 1][0] + (p[e][0] - p[e - 1][0]) * k, p[e - 1][1] + (p[e][1] - p[e - 1][1]) * k]
  const q = smooth(p, false, 5)
  c.fillStyle = 'rgba(255,255,255,.55)'; c.beginPath(); c.moveTo(4, low + 4); q.forEach(a => c.lineTo(a[0] + 4, a[1] + 3)); c.lineTo(p[e][0] + 4, low + 4); c.fill()
  pencil(c, q, seed, { w: 4, frame: Math.floor(clock * 7) })
  c.save(); c.translate(p[e][0], p[e][1]); c.rotate(.62 + Math.sin(clock * 23) * .05)
  const shape = (pts, col) => { c.fillStyle = col; c.beginPath(); pts.forEach(a => c.lineTo(a[0], a[1])); c.closePath(); c.fill() }
  shape([[0, 0], [-5, -13], [5, -13]], '#fff'); shape([[0, 0], [-2, -5], [2, -5]], LINE); shape([[-5, -13], [5, -13], [5, -42], [-5, -42]], CARAMEL); shape([[-5, -42], [5, -42], [5, -49], [-5, -49]], PINK)
  c.strokeStyle = LINE; c.lineWidth = 1.8; c.lineJoin = 'round'; c.beginPath(); [[0, 0], [-5, -13], [-5, -49], [5, -49], [5, -13]].forEach(a => c.lineTo(a[0], a[1])); c.closePath(); c.stroke(); c.restore()
}

const sceneOf = d => d.verdict === 'problem' ? 'fever' : d.verdict === 'healthy' ? 'day' : 'fog'
// The picture people share. No computer name or user name.
function card(canvas, d, machine, isExample, showApps) {
  const S = 2, c = canvas.getContext('2d'), font = (w, s) => { c.font = `${w} ${s}px "Segoe UI Variable Display", "Segoe UI", system-ui` }
  canvas.width = 1200 * S; canvas.height = 675 * S; c.scale(S, S)
  const [sky, ground] = SCENES[sceneOf(d)]
  c.fillStyle = sky; c.fillRect(0, 0, 1200, 675); c.fillStyle = ground; c.beginPath(); c.moveTo(0, 540); c.bezierCurveTo(360, 503, 744, 587, 1200, 580); c.lineTo(1200, 675); c.lineTo(0, 675); c.fill()
  const things = showApps ? d.pile : d.pile.filter(l => l.kind === 'disk'), b = new LoadedBunny({ mood: d.mood, rand: () => .6 }), p = new Pile()
  p.drop(things.map(l => ({ ...l, isBusy: false, half: Pile.sizeOf(l, d.lead && d.lead.cause === 'diskFull') })), 0)
  for (let i = 0; i < 300; i++) { b.stayStill(); b.step(1 / 60); p.step(1 / 60, b) }
  const k = things.length ? .92 : 1.15
  c.save(); c.translate(238, 604); c.scale(k, k); b.draw(c, LOOK); pile(c, p, new Map(things.map(l => [l.id, l])), 0); c.restore()

  const wrap = (text, width) => { const out = ['']; for (const word of text.split(' ')) { const t = out[out.length - 1], n = t ? t + ' ' + word : word; if (c.measureText(n).width > width && t) out.push(word); else out[out.length - 1] = n } return out }
  const names = d.pile.filter(l => l.kind !== 'disk').map(l => l.name), all = d.lead ? d.lead.evidence : [d.verdict === 'healthy' ? 'Checked and fine: ' + d.checkedAndFine.map((s, i) => i ? s[0].toLowerCase() + s.slice(1) : s[0].toLowerCase() + s.slice(1)).join(', ') + '.' : "There wasn't enough to go on for an honest answer."]
  const lines = (showApps ? all : all.filter(s => !names.some(n => s.includes(n)))).slice(0, 2), title = showApps ? d.headline : names.reduce((s, n) => s.replace(n, 'One app'), d.headline)
  c.textAlign = 'left'; c.textBaseline = 'alphabetic'; c.fillStyle = INK; c.globalAlpha = .84; font(500, 24); c.fillText(isExample ? 'Example readings' : 'Why is my PC slow?', 540, 80); c.globalAlpha = 1
  let size = 66, heads; do { font(700, size); c.letterSpacing = `${-size * .025}px`; heads = wrap(title, 610) } while ((heads.length > 3 || (heads.length > 1 && !heads[heads.length - 1].includes(' ') && size > 54)) && (size -= 4) > 40)
  c.letterSpacing = '0px'; font(400, 25); const body = lines.map(s => wrap(s, 600))
  let y = 338 - (heads.length * size * 1.1 + 22 + body.flat().length * 35) / 2 + size
  font(700, size); c.letterSpacing = `${-size * .025}px`; for (const s of heads) { c.fillText(s, 538, y); y += size * 1.1 } c.letterSpacing = '0px'
  font(400, 25); c.globalAlpha = .86; y += 2; for (const s of body) { for (const t of s) { c.fillText(t, 540, y); y += 34 } y += 9 } c.globalAlpha = 1
  font(600, 21); c.fillText('LapDoc', 540, 616); font(400, 21); c.textAlign = 'right'; c.globalAlpha = .84; if (machine) c.fillText(machine, 1140, 616); c.globalAlpha = 1
}
root.Draw = { LOOK, SCENES, sceneOf, addIcon, pile, night, graph, card }
})(window)
