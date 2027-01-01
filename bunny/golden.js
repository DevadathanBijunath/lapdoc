// node bunny/golden.js : writes Tests/DiagnosisTests/golden.json, the exact pose after every movement.
// A port of the bunny is right when it reaches the same poses.
require('./bunny.js')
const fs = require('fs')

const round = value => +value.toFixed(4)
const MOVEMENTS = [      // [movement, mood]
  [null, 'healthy'], [null, 'tired'], [null, 'sick'], [null, 'verySick'], [null, 'sleeping'],
  ['binky', 'healthy'], ['boop', 'healthy'], ['groom', 'healthy'], ['wave', 'healthy'],
  ['yawn', 'tired'], ['nod', 'tired'], ['sneeze', 'sick'], ['shiver', 'sick'],
  ['peek', 'verySick'], ['sigh', 'verySick'], ['dream', 'sleeping'], ['pull', 'healthy'],
]
const poses = []

for (const [action, mood] of MOVEMENTS) {
  // Nothing may happen by chance, or the poses would differ every time.
  const bunny = new Bunny({ mood, rand: () => .6 })
  bunny.nextIdle = 99
  bunny.blinkAt = 99
  if (action === 'pull') bunny.pull(90, -130)
  else if (action) bunny.play(action)
  for (let i = 1; i <= 60; i++) {
    bunny.step(1 / 60)
    if (action === 'pull' && i === 30) bunny.letGo()
    if (i % 15 !== 0) continue
    const springs = {}
    for (const name in bunny.s) springs[name] = round(bunny.s[name].v)
    poses.push({
      action, mood, t: i / 60, py: round(bunny.py), springs,
      earL: bunny.ears[0].a.map(round), earR: bunny.ears[1].a.map(round), top: bunny.D(0, -250).map(round),
    })
  }
}

const setup = 'rand always 0.6, nextIdle 99, blinkAt 99, step(1/60)'
const file = __dirname + '/../Tests/DiagnosisTests/golden.json'
fs.writeFileSync(file, JSON.stringify({ setup, poses }, null, 1))
console.log(poses.length, 'poses')
