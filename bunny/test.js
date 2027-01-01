// node bunny/test.js : no mood ever goes wild, and every movement ends.
require('./bunny.js')

const FRAME = 1 / 60
const ONE_MINUTE = 3600      // frames

for (const mood of Object.keys(BUNNY_MOODS)) {
  const bunny = new Bunny({ mood })
  for (let i = 0; i < ONE_MINUTE; i++) {
    bunny.step(FRAME)
    if (i % 500 == 9) bunny.pull(190, -190)
    if (i % 500 == 40) bunny.letGo()
    if (i % 700 == 300) bunny.poke()
    for (const ear of bunny.ears) {
      if (!ear.a.every(isFinite)) throw mood
    }
    for (const name in bunny.s) {
      const value = bunny.s[name].v
      if (!isFinite(value) || Math.abs(value) > 400) throw mood + ' ' + name
    }
    if (bunny.py > 0) throw 'floor'
  }
}

for (const name of Object.keys(BUNNY_ACTIONS)) {
  const bunny = new Bunny({})
  bunny.play(name)
  let time = 0
  while (bunny.action && bunny.action.name === name && time < 6) {
    bunny.step(FRAME)
    time += FRAME
  }
  if (time >= 6) throw name + ' never ends'
}

console.log('ok: 1 minute of each mood, ' + Object.keys(BUNNY_ACTIONS).length + ' movements finish')
