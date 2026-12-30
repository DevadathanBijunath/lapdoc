// The window. The page inside it is the same one the Windows version uses, and it can only ask for a few named things.
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import Gdk from 'gi://Gdk?version=4.0'
import Gtk from 'gi://Gtk?version=4.0'
import WebKit from 'gi://WebKit?version=6.0'
import { measure, close } from './reader.mjs'
import { openPlace, installed } from './desktop.mjs'
import { sandboxBlocked } from './reader.mjs'

const HOME = 'lapdoc://app/'      // never leaves the PC: it is only the folder with the page
const TYPES = { html: 'text/html', css: 'text/css', js: 'text/javascript' }
// The page talks to the Windows version's web view. This gives it the same two words here.
const BRIDGE = `window.LapDocOS = 'linux'; { const ears = []
window.chrome = { webview: { postMessage: m => window.webkit.messageHandlers.lapdoc.postMessage(JSON.stringify(m)), addEventListener: (_, f) => ears.push(f) } }
Object.defineProperty(window, 'lapdocHears', { value: data => ears.forEach(f => f({ data })) }) }`
const SKIES = { night: ['#24326c', '#fff'], day: ['#bbd8f4', '#1e2b5c'], fever: ['#f9cfc0', '#1e2b5c'], fog: ['#d5dbea', '#1e2b5c'] }

export function run(folders, { example, measuring }) {
  const app = new Gtk.Application({ application_id: 'io.github.devadathanbijunath.LapDoc', flags: example || measuring ? Gio.ApplicationFlags.NON_UNIQUE : Gio.ApplicationFlags.DEFAULT_FLAGS })
  app.connect('activate', () => { if (app.active_window) app.active_window.present(); else if (sandboxBlocked()) sorry(app); else open(app, folders, example, measuring) })
  // Not from inside a promise: everything that waits would then wait forever.
  return new Promise(done => GLib.idle_add(GLib.PRIORITY_DEFAULT, () => { done(app.run([])); return GLib.SOURCE_REMOVE }))
}

/// Better a plain sentence than a crash.
function sorry(app) {
  const words = new Gtk.Label({ label: 'This system only lets installed apps show their page safely.\n\nPlease install LapDoc from its .deb file instead.', wrap: true, justify: Gtk.Justification.CENTER, margin_start: 32, margin_end: 32, margin_top: 32, margin_bottom: 32 })
  new Gtk.ApplicationWindow({ application: app, title: 'LapDoc', default_width: 420, child: words }).present()
}

function open(app, folders, example, measuring) {
  const paint = new Gtk.CssProvider(), title = new Gtk.HeaderBar(), win = new Gtk.ApplicationWindow({ application: app, title: 'LapDoc', default_width: 1000, default_height: 730, icon_name: 'io.github.devadathanbijunath.LapDoc' })
  win.set_titlebar(title); win.add_css_class('lapdoc')
  Gtk.StyleContext.add_provider_for_display(win.get_display(), paint, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
  // The title bar takes the colour of the sky.
  const sky = name => { const [back, ink] = SKIES[name] || SKIES.night, css = `window.lapdoc, window.lapdoc headerbar { background: ${back}; color: ${ink}; box-shadow: none; border: none; } window.lapdoc headerbar button { color: ${ink}; }`; if (paint.load_from_string) paint.load_from_string(css); else paint.load_from_data(css, -1) }
  sky('night')

  const context = new WebKit.WebContext()
  context.get_security_manager().register_uri_scheme_as_secure('lapdoc')
  context.register_uri_scheme('lapdoc', request => {
    const name = request.get_path().replace(/^\//, ''), file = /^[\w-]+\.(html|css|js)$/.test(name) && folders.map(f => Gio.File.new_for_path(f + '/' + name)).find(f => f.query_exists(null))
    if (!file) { request.finish_error(new GLib.Error(Gio.IOErrorEnum, Gio.IOErrorEnum.NOT_FOUND, 'No such page')); return }
    const [, data] = file.load_contents(null)
    request.finish(Gio.MemoryInputStream.new_from_bytes(new GLib.Bytes(data)), data.length, TYPES[name.split('.')[1]])
  })
  const words = new WebKit.UserContentManager()
  words.add_script(WebKit.UserScript.new(BRIDGE, WebKit.UserContentInjectedFrames.TOP_FRAME, WebKit.UserScriptInjectionTime.START, null, null))
  words.register_script_message_handler('lapdoc', null)
  const view = new WebKit.WebView({ web_context: context, network_session: WebKit.NetworkSession.new_ephemeral(), user_content_manager: words, vexpand: true, hexpand: true,
    // The bunny is drawn by the processor anyway. Leaving the graphics layer out made it five to seven times cheaper on a computer without a graphics chip.
    settings: new WebKit.Settings({ hardware_acceleration_policy: WebKit.HardwareAccelerationPolicy.NEVER, enable_developer_extras: false, enable_webgl: false, enable_webrtc: false, enable_media: false, enable_html5_database: false, enable_html5_local_storage: false, enable_back_forward_navigation_gestures: false }) })
  const c = new Gdk.RGBA(); c.parse('#24326c'); view.set_background_color(c)
  view.set_size_request(880, 560); win.set_child(view)
  view.connect('context-menu', () => true)
  view.connect('permission-request', (_, r) => { r.deny(); return true })
  view.connect('create', () => null)
  view.connect('decide-policy', (_, decision, type) => {
    if (type === WebKit.PolicyDecisionType.RESPONSE) return false
    if (type === WebKit.PolicyDecisionType.NAVIGATION_ACTION && decision.get_navigation_action().get_request().get_uri().startsWith(HOME)) return false
    decision.ignore(); return true
  })

  let apps = [], busy = false, ready = false, gone = false
  const say = m => { if (ready && !gone) view.evaluate_javascript(`lapdocHears(${JSON.stringify(m)})`, -1, null, null, null, (_, r) => { try { view.evaluate_javascript_finish(r) } catch (e) { if (!gone) console.error('page: ' + e.message) } }) }
  const front = () => say({ kind: 'front', on: win.is_active })
  win.connect('notify::is-active', front); win.connect('close-request', () => { gone = true; return false })

  /// The only things the page can ask for.
  const heard = {
    hello: () => { ready = true; front(); if (example) say({ kind: 'icons', icons: exampleIcons() }) },
    scene: m => sky(m.name),
    check: async () => {
      if (busy) return
      busy = true; let r = {}; apps = []
      try {
        const m = await measure(say); r = m.readings; apps = m.apps || []
        // Pictures only for what may end up on the bunny.
        apps.forEach((a, i) => { if (a.id && a.info && (a.memory > 100e6 || a.cores > 0.5)) r.apps[i].icon = picture(a.info) })
      } catch (e) { console.error('check: ' + e.message + '\n' + e.stack) }      // nothing readable: the page says it isn't sure
      busy = false; say({ kind: 'readings', readings: r })
    },
    open: m => { const text = openPlace(String(m.what)); if (text) say({ kind: 'said', text }) },
    close: async m => {
      const a = apps.find(a => a.id && a.id === m.id); let how = 'gone'
      if (a) try { how = await close(a) } catch (e) { how = 'open'; console.error('close: ' + e.message) }
      say({ kind: 'closed', id: m.id, how })
    },
    save: m => save(win, String(m.png || ''), text => say({ kind: 'said', text })),
  }
  words.connect('script-message-received::lapdoc', (_, v) => { let m; try { m = JSON.parse(v.to_string()) } catch { return } if (m && Object.hasOwn(heard, m.do)) heard[m.do](m) })
  view.load_uri(`${HOME}index.html?example=${encodeURIComponent(example || '')}&measure=${encodeURIComponent(measuring || '')}`)
  win.present()
}

/// An app's icon as the page can show it, or null.
function picture(info) {
  try {
    const icon = info.get_icon(); if (!icon) return null
    const f = Gtk.IconTheme.get_for_display(Gdk.Display.get_default()).lookup_by_gicon(icon, 192, 1, Gtk.TextDirection.NONE, 0).get_file(), path = f && f.get_path()
    const type = path && (path.endsWith('.png') ? 'image/png' : path.endsWith('.svg') ? 'image/svg+xml' : null)
    if (!type) return null
    const [, data] = f.load_contents(null)
    return data.length > 2e6 ? null : `data:${type};base64,${GLib.base64_encode(data)}`
  } catch { return null }
}
function exampleIcons() {
  const all = installed(), out = {}
  for (const [id, names] of [['example.browser', ['firefox', 'firefox_firefox', 'org.mozilla.firefox', 'firefox-esr']], ['example.photos', ['org.gnome.Loupe', 'org.gnome.eog', 'org.gnome.Shotwell', 'org.kde.gwenview']], ['example.music', ['org.gnome.Rhythmbox3', 'rhythmbox', 'org.gnome.Music', 'org.kde.elisa']], ['example.notes', ['org.gnome.TextEditor', 'org.gnome.gedit', 'org.kde.kwrite', 'org.kde.kate']]]) { const info = all.id(names); if (info) out[id] = picture(info) }
  return out
}

function save(win, png, said) {
  let data; try { data = GLib.base64_decode(png) } catch { return }
  if (data.length < 8 || data[0] !== 0x89 || data[1] !== 0x50) return
  const ask = new Gtk.FileChooserNative({ title: 'Save as image', transient_for: win, modal: true, action: Gtk.FileChooserAction.SAVE, accept_label: 'Save', cancel_label: 'Cancel' })
  ask.set_current_name('Laptop check.png')
  const pictures = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_PICTURES); if (pictures) try { ask.set_current_folder(Gio.File.new_for_path(pictures)) } catch { }
  save.asking = ask      // or it would be tidied away while it is open
  ask.connect('response', (_, answer) => {
    save.asking = null
    if (answer !== Gtk.ResponseType.ACCEPT) return
    try { ask.get_file().replace_contents(data, null, false, Gio.FileCreateFlags.REPLACE_DESTINATION, null); said('Saved.') } catch { said('The picture could not be saved there.') }
  })
  ask.show()
}
