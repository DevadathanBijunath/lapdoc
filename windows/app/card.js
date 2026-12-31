// The picture people can save and share. It never shows a computer name or a user name.
(function (root) {
'use strict'

const { LOOK, SCENES, INK, TITLE_FONT, sceneOf, wrap } = root.Draw
const WIDTH = 1200
const HEIGHT = 675
const SHARPNESS = 2                  // pixels for every unit, so it looks good on any screen
const TEXT_LEFT = 540
const FAINT = .84

function setFont(c, weight, size) {
  c.font = `${weight} ${size}px ${TITLE_FONT}`
}
// Big letters look better a little closer together.
function setTitleFont(c, size) {
  setFont(c, 700, size)
  c.letterSpacing = `${-size * .025}px`
}
function setBodyFont(c) {
  setFont(c, 400, 25)
}

function card(canvas, d, machine, isExample, showApps) {
  const c = canvas.getContext('2d')
  canvas.width = WIDTH * SHARPNESS
  canvas.height = HEIGHT * SHARPNESS
  c.scale(SHARPNESS, SHARPNESS)
  drawBackground(c, SCENES[sceneOf(d)])
  drawBunny(c, d, showApps)
  drawWords(c, wordsFor(d, showApps), machine, isExample)
}

function drawBackground(c, [sky, ground]) {
  c.fillStyle = sky
  c.fillRect(0, 0, WIDTH, HEIGHT)
  c.fillStyle = ground
  c.beginPath()
  c.moveTo(0, 540)
  c.bezierCurveTo(360, 503, 744, 587, WIDTH, 580)
  c.lineTo(WIDTH, HEIGHT)
  c.lineTo(0, HEIGHT)
  c.fill()
}

function drawBunny(c, d, showApps) {
  const things = showApps ? d.pile : d.pile.filter(load => load.kind === 'disk')
  const diskLeads = d.lead && d.lead.cause === 'diskFull'
  const bunny = new LoadedBunny({ mood: d.mood, rand: () => .6 })
  const pile = new Pile()
  pile.drop(things.map(load => ({ ...load, isBusy: false, half: Pile.sizeOf(load, diskLeads) })), 0)
  for (let i = 0; i < 300; i++) {      // five seconds, until everything lies still
    bunny.stayStill()
    bunny.step(1 / 60)
    pile.step(1 / 60, bunny)
  }
  const size = things.length ? .92 : 1.15
  c.save()
  c.translate(238, 604)
  c.scale(size, size)
  bunny.draw(c, LOOK)
  root.Draw.pile(c, pile, new Map(things.map(load => [load.id, load])), 0)
  c.restore()
}

// The headline and at most two sentences. With `showApps` off, no app is named.
function wordsFor(d, showApps) {
  const evidence = d.lead ? d.lead.evidence : [withoutProblem(d)]
  if (showApps) return { title: d.headline, sentences: evidence.slice(0, 2) }
  const names = d.pile.filter(load => load.kind !== 'disk').map(load => load.name)
  const namesNone = sentence => !names.some(name => sentence.includes(name))
  return {
    title: names.reduce((title, name) => title.replace(name, 'One app'), d.headline),
    sentences: evidence.filter(namesNone).slice(0, 2),
  }
}

function withoutProblem(d) {
  if (d.verdict !== 'healthy') return "There wasn't enough to go on for an honest answer."
  const parts = d.checkedAndFine.map(part => part[0].toLowerCase() + part.slice(1))
  return 'Checked and fine: ' + parts.join(', ') + '.'
}

// The biggest title that fits in three lines and doesn't leave one word alone on the last.
function fitTitle(c, title) {
  let size = 66
  for (;;) {
    setTitleFont(c, size)
    const lines = wrap(c, title, 610)
    const endsAlone = lines.length > 1 && !lines[lines.length - 1].includes(' ')
    const isTooBig = lines.length > 3 || (endsAlone && size > 54)
    if (!isTooBig) return { size, lines }
    size -= 4
    if (size <= 40) return { size, lines }
  }
}

function drawWords(c, { title, sentences }, machine, isExample) {
  c.textAlign = 'left'
  c.textBaseline = 'alphabetic'
  c.fillStyle = INK
  c.globalAlpha = FAINT
  setFont(c, 500, 24)
  c.fillText(isExample ? 'Example readings' : 'Why is my PC slow?', TEXT_LEFT, 80)
  c.globalAlpha = 1

  const { size, lines } = fitTitle(c, title)
  c.letterSpacing = '0px'
  setBodyFont(c)
  const body = sentences.map(sentence => wrap(c, sentence, 600))
  const height = lines.length * size * 1.1 + 22 + body.flat().length * 35
  let y = 338 - height / 2 + size      // in the middle

  setTitleFont(c, size)
  for (const line of lines) {
    c.fillText(line, TEXT_LEFT - 2, y)
    y += size * 1.1
  }
  c.letterSpacing = '0px'
  setBodyFont(c)
  c.globalAlpha = .86
  y += 2
  for (const sentence of body) {
    for (const line of sentence) {
      c.fillText(line, TEXT_LEFT, y)
      y += 34
    }
    y += 9
  }
  c.globalAlpha = 1

  setFont(c, 600, 21)
  c.fillText('LapDoc', TEXT_LEFT, 616)
  setFont(c, 400, 21)
  c.textAlign = 'right'
  c.globalAlpha = FAINT
  if (machine) c.fillText(machine, WIDTH - 60, 616)
  c.globalAlpha = 1
}

root.Draw.card = card
})(window)
