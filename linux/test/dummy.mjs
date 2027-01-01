// A stand-in for testing "ask this app to close" without risking real work.
// It holds memory, so that it lands on the bunny.
//
//   plain    closes when asked
//   refuse   says no the first time
//   hide     hides instead of closing
//   frozen   hangs when asked, like an app that crashed halfway
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import Gtk from 'gi://Gtk?version=4.0'

const APP_ID = 'io.github.devadathanbijunath.LapDocDummy'
const how = ARGV[0] || 'plain'
const held = new Uint8Array(1200 << 20).fill(1)
let timesAsked = 0

GLib.set_prgname(APP_ID)
const app = new Gtk.Application({ application_id: APP_ID, flags: Gio.ApplicationFlags.DEFAULT_FLAGS })

function asked() {
  while (how === 'frozen') GLib.usleep(1e6)
  const saysNo = how === 'refuse' && timesAsked++ === 0
  if (!saysNo) app.quit()
}

const quit = new Gio.SimpleAction({ name: 'quit' })
quit.connect('activate', asked)
app.add_action(quit)

app.connect('activate', () => {
  app.hold()
  const window = new Gtk.ApplicationWindow({
    application: app,
    title: 'LapDoc dummy',
    default_width: 260,
    default_height: 90,
    child: new Gtk.Label({ label: 'A test window. It holds 1.2 GB.' }),
  })
  window.connect('close-request', () => {
    if (how === 'hide') window.hide()
    else asked()
    return true
  })
  window.present()
})
app.run([])
held.fill(0)      // used once more here, so that it isn't thrown away early
