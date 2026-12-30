// A stand-in for testing "ask this app to close" without risking real work. It holds memory so that it lands on the bunny.
// plain: closes. refuse: says no the first time. hide: hides instead of closing.
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import Gtk from 'gi://Gtk?version=4.0'
const how = ARGV[0] || 'plain', held = new Uint8Array(1200 << 20).fill(1), id = 'io.github.devadathanbijunath.LapDocDummy'
GLib.set_prgname(id)
const app = new Gtk.Application({ application_id: id, flags: Gio.ApplicationFlags.DEFAULT_FLAGS }); let asked = 0
const quit = new Gio.SimpleAction({ name: 'quit' }); quit.connect('activate', () => { if (how !== 'refuse' || asked++) app.quit() }); app.add_action(quit)
app.connect('activate', () => {
  app.hold()
  const w = new Gtk.ApplicationWindow({ application: app, title: 'LapDoc dummy', default_width: 260, default_height: 90, child: new Gtk.Label({ label: 'A test window. It holds 1.2 GB.' }) })
  w.connect('close-request', () => { if (how === 'hide') w.hide(); else if (how !== 'refuse' || asked++) app.quit(); return true }); w.present()
})
app.run([]); held.fill(0)
