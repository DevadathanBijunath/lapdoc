// gjs -m linux/test/closing.mjs <expected> [second expected]
// With --force at the end, an app that stays open is then forced to quit. `forced` does that without asking first.
// Finds the test window from dummy.mjs, checks what was read about it, and asks it to close.
import System from 'system'
import { measure, close, forceQuit } from '../src/reader.mjs'

const DUMMY_MEMORY = 1.25 * 2 ** 30            // what it holds, and a little of its own
const ALLOWED = 0.2 * 2 ** 30

function fail(why) {
  printerr('FAILED  ' + why)
  System.exit(1)
}

for (const wanted of ARGV.filter(word => word !== '--force')) {
  let beats = 0
  const { apps, readings } = await measure(() => beats++)
  const { memory, cpu, disk, uptimeDays } = readings
  if (beats !== 30 || !memory || !cpu || !disk || !(uptimeDays > 0)) {
    fail('readings ' + JSON.stringify({ ...readings, apps: 0 }))
  }

  const dummy = apps.find(app => app.name === 'LapDoc dummy' && app.id)
  if (!dummy) {
    const big = readings.apps.filter(app => app.memoryBytes > 2e8)
    fail('the dummy was not found: ' + JSON.stringify(big))
  }
  if (Math.abs(dummy.memory - DUMMY_MEMORY) > ALLOWED) fail('its memory is ' + dummy.memory)
  if (!dummy.canClose) fail("it can't be asked")
  if (await forceQuit({ ...dummy, id: null }) !== 'refused') fail('only an app with an id may be forced')

  const how = wanted === 'forced' ? await forceQuit(dummy).then(how => how === 'closed' ? 'forced' : how) : await close(dummy)
  if (how !== wanted) fail(`it said ${how}, wanted ${wanted}`)
  if (how === 'open' && ARGV.includes('--force')) {
    const forced = await forceQuit(dummy)
    if (forced !== 'closed') fail(`force quit said ${forced}`)
    print('ok  force quit')
  }
  print(`ok  ${dummy.windows.length ? 'window' : 'Quit'}: ${how}`)
}
System.exit(0)
