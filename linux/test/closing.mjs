// gjs -m linux/test/closing.mjs <expected> [second expected] : finds the dummy, checks what was read about it, and asks it to close.
import System from 'system'
import { measure, close } from '../src/reader.mjs'
const fail = why => { printerr('FAILED  ' + why); System.exit(1) }
for (const wanted of ARGV) {
  let beats = 0; const { apps, readings: r } = await measure(() => beats++), a = apps.find(a => a.name === 'LapDoc dummy' && a.id)
  if (beats !== 30 || !r.memory || !r.cpu || !r.disk || !(r.uptimeDays > 0)) fail('readings ' + JSON.stringify({ ...r, apps: 0 }))
  if (!a) fail('the dummy was not found: ' + JSON.stringify(r.apps.filter(a => a.memoryBytes > 2e8)))
  if (Math.abs(a.memory - 1.25 * 2 ** 30) > 0.2 * 2 ** 30) fail('its memory is ' + a.memory)
  if (!a.canClose) fail("it can't be asked")
  const how = await close(a)
  if (how !== wanted) fail(`it said ${how}, wanted ${wanted}`)
  print(`ok  ${a.windows.length ? 'window' : 'Quit'}: ${how}`)
}
System.exit(0)
