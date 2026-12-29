// Writes Tests/DiagnosisTests/golden.json: the exact pose after every movement, so a port can be checked against it.
require('./bunny.js')
const fs = require('fs'), r = v => +v.toFixed(4), out = []
for (const [action, mood] of [[null, 'healthy'], [null, 'tired'], [null, 'sick'], [null, 'verySick'], [null, 'sleeping'], ['binky', 'healthy'], ['boop', 'healthy'], ['groom', 'healthy'], ['wave', 'healthy'], ['yawn', 'tired'], ['nod', 'tired'], ['sneeze', 'sick'], ['shiver', 'sick'], ['peek', 'verySick'], ['sigh', 'verySick'], ['dream', 'sleeping'], ['pull', 'healthy']]) {
  const b = new Bunny({ mood, rand: () => .6 }); b.nextIdle = 99; b.blinkAt = 99
  if (action === 'pull') b.pull(90, -130); else if (action) b.play(action)
  for (let i = 1; i <= 60; i++) { b.step(1 / 60); if (action === 'pull' && i === 30) b.letGo()
    if (i % 15 === 0) { const s = {}; for (const k in b.s) s[k] = r(b.s[k].v); out.push({ action, mood, t: i / 60, py: r(b.py), springs: s, earL: b.ears[0].a.map(r), earR: b.ears[1].a.map(r), top: b.D(0, -250).map(r) }) } }
}
fs.writeFileSync(__dirname + '/../Tests/DiagnosisTests/golden.json', JSON.stringify({ setup: 'rand always 0.6, nextIdle 99, blinkAt 99, step(1/60)', poses: out }, null, 1)); console.log(out.length, 'poses')
