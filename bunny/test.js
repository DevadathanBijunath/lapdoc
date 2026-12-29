require('./bunny.js')
for (const m of Object.keys(BUNNY_MOODS)) { const b = new Bunny({ mood: m }); for (let i = 0; i < 3600; i++) { b.step(1 / 60); if (i % 500 == 9) b.pull(190, -190); if (i % 500 == 40) b.letGo(); if (i % 700 == 300) b.poke()
  for (const e of b.ears) if (!e.a.every(isFinite)) throw m; for (const k in b.s) if (!isFinite(b.s[k].v) || Math.abs(b.s[k].v) > 400) throw m + ' ' + k } if (b.py > 0) throw 'floor' }
for (const n of Object.keys(BUNNY_ACTIONS)) { const b = new Bunny({}); b.play(n); let t = 0; while (b.action && b.action.name === n && t < 6) { b.step(1 / 60); t += 1 / 60 } if (t >= 6) throw n + ' never ends' }
console.log('ok: 1 minute of each mood, ' + Object.keys(BUNNY_ACTIONS).length + ' movements finish')
