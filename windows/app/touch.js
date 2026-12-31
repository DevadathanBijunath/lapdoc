// Touching the bunny with the mouse or a finger: pull its ears, poke it, or drag a thing off its head.
'use strict'

let taken = null         // the thing being dragged
let grabbed = null       // where the bunny itself was touched

function thingAt(x, y) {
  const id = pile.hit(...toUnits(x, y))
  return id ? loads.get(id) : null
}
const isOverStage = event => !event.target.closest('main > *, dialog, button')
const isOnBunny = ([x, y]) => Math.abs(x) < 200 && y > -400 && y < 30

addEventListener('pointerdown', event => {
  if (event.button || !isOverStage(event) || $('dialog[open]')) return
  const { clientX: x, clientY: y } = event
  const at = toUnits(x, y)
  const load = thingAt(x, y)
  if (load) {
    const item = pile.get(load.id)
    taken = { load, dx: item.x - at[0], dy: item.y - at[1], x, y, moved: false }
  } else if (isOnBunny(at)) {
    grabbed = { x, y, pulling: false }
  }
  if (!taken && !grabbed) return
  body.setPointerCapture(event.pointerId)
  body.style.cursor = 'grabbing'
  event.preventDefault()
})

addEventListener('pointermove', event => {
  const at = toUnits(event.clientX, event.clientY)
  if (state.phase !== 'checking') look(at[0], at[1])
  if (taken) dragThing(event, at)
  else if (grabbed) pullBunny(event)
  else body.style.cursor = isOverStage(event) && thingAt(event.clientX, event.clientY) ? 'grab' : ''
})

function dragThing(event, at) {
  if (!taken.moved) {
    const distance = Math.abs(event.clientX - taken.x) + Math.abs(event.clientY - taken.y)
    if (distance < 5) return      // a hand is never quite still
    taken.moved = true
    state.isDragging = true
    stage.classList.add('front')
  }
  pile.hold(taken.load.id, at[0] + taken.dx, at[1] + taken.dy)
  stir()
}

function pullBunny(event) {
  const k = scale()
  const dx = (event.clientX - grabbed.x) / k
  const dy = (event.clientY - grabbed.y) / k
  if (Math.abs(dx) + Math.abs(dy) > 8) grabbed.pulling = true
  if (!grabbed.pulling) return
  bunny.pull(dx, dy)
  stir()
}

function letGo(cancelled) {
  body.style.cursor = ''
  if (taken) {
    dropTaken(cancelled)
  } else if (grabbed) {
    if (grabbed.pulling) bunny.letGo()
    else bunny.poke()
    stir()
  }
  grabbed = null
}

// Dragged clear of the pile means "close this one?", and that is always asked first.
function dropTaken(cancelled) {
  const { load, moved } = taken
  taken = null
  state.isDragging = false
  stage.classList.remove('front')
  if (moved && pile.release(load.id)) {
    if (cancelled) {
      pile.putBack(load.id)
    } else {
      state.isDragging = true
      askFirst(load.fix, load.id)
    }
  }
  stir()
}

addEventListener('pointerup', () => letGo(false))
addEventListener('pointercancel', () => letGo(true))
document.documentElement.addEventListener('pointerleave', () => {
  if (state.phase !== 'checking' && !taken && !grabbed) look(null)
})
