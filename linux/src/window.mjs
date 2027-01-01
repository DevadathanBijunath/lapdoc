// The window. The page inside it is the same one the Windows version uses.
// The page can only ask for the few things named in `heard`, near the end of open().
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import Gdk from 'gi://Gdk?version=4.0'
import Gtk from 'gi://Gtk?version=4.0'
import WebKit from 'gi://WebKit?version=6.0'
import { measure, close, forceQuit, sandboxBlocked } from './reader.mjs'
import { openPlace, installed } from './desktop.mjs'
import { APP_ID } from './host.mjs'

const HOME = 'lapdoc://app/'                   // never leaves the PC: it is only the folder with the page
const TYPES = { html: 'text/html', css: 'text/css', js: 'text/javascript' }
const SKIES = {                                // [sky, letters], the same as in the page's style.css
  night: ['#24326c', '#fff'],
  day: ['#bbd8f4', '#1e2b5c'],
  fever: ['#f9cfc0', '#1e2b5c'],
  fog: ['#d5dbea', '#1e2b5c'],
}

// The page talks to the Windows version's web view. This gives it the same two words here.
const BRIDGE = `
  window.LapDocOS = 'linux'
  {
    const listeners = []
    const toLapDoc = window.webkit.messageHandlers.lapdoc
    window.chrome = {
      webview: {
        postMessage: message => toLapDoc.postMessage(JSON.stringify(message)),
        addEventListener: (_, listener) => listeners.push(listener),
      },
    }
    Object.defineProperty(window, 'lapdocHears', {
      value: data => listeners.forEach(listener => listener({ data })),
    })
  }`

/// `folders` are the places to look for the page's files.
export function run(folders, { example, measuring }) {
  const { NON_UNIQUE, DEFAULT_FLAGS } = Gio.ApplicationFlags
  const app = new Gtk.Application({
    application_id: APP_ID,
    flags: example || measuring ? NON_UNIQUE : DEFAULT_FLAGS,
  })
  app.connect('activate', () => {
    if (app.active_window) app.active_window.present()
    else if (sandboxBlocked()) sorry(app)
    else open(app, folders, example, measuring)
  })
  // Not from inside a promise: everything that waits would then wait forever.
  return new Promise(done => {
    GLib.idle_add(GLib.PRIORITY_DEFAULT, () => {
      done(app.run([]))
      return GLib.SOURCE_REMOVE
    })
  })
}

/// Better a plain sentence than a crash.
function sorry(app) {
  const margin = 32
  const words = new Gtk.Label({
    label: 'This system only lets installed apps show their page safely.\n\n' +
      'Please use the .deb file or the AppImage instead.',
    wrap: true,
    justify: Gtk.Justification.CENTER,
    margin_start: margin,
    margin_end: margin,
    margin_top: margin,
    margin_bottom: margin,
  })
  new Gtk.ApplicationWindow({ application: app, title: 'LapDoc', default_width: 420, child: words }).present()
}

function open(app, folders, example, measuring) {
  const window = new Gtk.ApplicationWindow({
    application: app,
    title: 'LapDoc',
    default_width: 1000,
    default_height: 730,
    icon_name: APP_ID,
  })
  const setSky = makeTitleBar(window)
  setSky('night')

  const fromPage = new WebKit.UserContentManager()
  const view = makePage(folders, fromPage)
  window.set_child(view)

  let apps = []                                // what the last check found, for closing one of them
  let isBusy = false
  let isReady = false                          // the page is listening
  let isGone = false                           // the window was closed

  /// Tells the page something.
  function say(message) {
    if (!isReady || isGone) return
    const code = `lapdocHears(${JSON.stringify(message)})`
    view.evaluate_javascript(code, -1, null, null, null, (_, result) => {
      try {
        view.evaluate_javascript_finish(result)
      } catch (error) {
        if (!isGone) console.error('page: ' + error.message)
      }
    })
  }
  const sayFront = () => say({ kind: 'front', on: window.is_active })
  window.connect('notify::is-active', sayFront)
  window.connect('close-request', () => {
    isGone = true
    return false
  })

  async function check() {
    if (isBusy) return
    isBusy = true
    apps = []
    let readings = {}                          // nothing readable: the page says it isn't sure
    try {
      const measured = await measure(say)
      readings = measured.readings
      apps = measured.apps || []
      addPictures(readings, apps)
    } catch (error) {
      console.error('check: ' + error.message + '\n' + error.stack)
    }
    isBusy = false
    say({ kind: 'readings', readings })
  }

  /// `ask` is close or forceQuit. `kind` is what the page hears.
  async function closeOne(id, ask, kind) {
    const wanted = apps.find(found => found.id && found.id === id)
    let how = 'gone'
    if (wanted) {
      try {
        how = await ask(wanted)
      } catch (error) {
        how = 'open'
        console.error('close: ' + error.message)
      }
    }
    say({ kind, id, how })
  }

  /// The only things the page can ask for.
  const heard = {
    hello: () => {
      isReady = true
      sayFront()
      if (example) say({ kind: 'icons', icons: exampleIcons() })
    },
    scene: message => setSky(message.name),
    check,
    open: message => {
      const text = openPlace(String(message.what))
      if (text) say({ kind: 'said', text })
    },
    close: message => closeOne(message.id, close, 'closed'),
    force: message => closeOne(message.id, forceQuit, 'forced'),
    save: message => save(window, String(message.png || ''), text => say({ kind: 'said', text })),
  }
  fromPage.connect('script-message-received::lapdoc', (_, value) => {
    let message
    try {
      message = JSON.parse(value.to_string())
    } catch {
      return
    }
    if (message && Object.hasOwn(heard, message.do)) heard[message.do](message)
  })

  const exampleOption = encodeURIComponent(example || '')
  const measureOption = encodeURIComponent(measuring || '')
  view.load_uri(`${HOME}index.html?example=${exampleOption}&measure=${measureOption}`)
  window.present()
}

/// The title bar takes the colour of the sky. Returns a function that sets it.
function makeTitleBar(window) {
  const paint = new Gtk.CssProvider()
  window.set_titlebar(new Gtk.HeaderBar())
  window.add_css_class('lapdoc')
  const priority = Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
  Gtk.StyleContext.add_provider_for_display(window.get_display(), paint, priority)
  return name => {
    const [sky, letters] = SKIES[name] || SKIES.night
    const css = `
      window.lapdoc, window.lapdoc headerbar {
        background: ${sky}; color: ${letters}; box-shadow: none; border: none;
      }
      window.lapdoc headerbar button { color: ${letters}; }`
    if (paint.load_from_string) paint.load_from_string(css)
    else paint.load_from_data(css, -1)         // before GTK 4.12
  }
}

// ---- the page. It is kept away from the internet, and from everything else it doesn't need.

function makePage(folders, fromPage) {
  const context = new WebKit.WebContext()
  context.get_security_manager().register_uri_scheme_as_secure('lapdoc')
  context.register_uri_scheme('lapdoc', request => answerRequest(request, folders))

  const { TOP_FRAME } = WebKit.UserContentInjectedFrames
  const { START } = WebKit.UserScriptInjectionTime
  fromPage.add_script(WebKit.UserScript.new(BRIDGE, TOP_FRAME, START, null, null))
  fromPage.register_script_message_handler('lapdoc', null)

  const view = new WebKit.WebView({
    web_context: context,
    network_session: WebKit.NetworkSession.new_ephemeral(),
    user_content_manager: fromPage,
    vexpand: true,
    hexpand: true,
    settings: new WebKit.Settings({
      // The bunny is drawn by the processor anyway. Leaving the graphics layer out made it
      // five to seven times cheaper on a computer without a graphics chip.
      hardware_acceleration_policy: WebKit.HardwareAccelerationPolicy.NEVER,
      enable_developer_extras: false,
      enable_webgl: false,
      enable_webrtc: false,
      enable_media: false,
      enable_html5_database: false,
      enable_html5_local_storage: false,
      enable_back_forward_navigation_gestures: false,
    }),
  })
  const nightSky = new Gdk.RGBA()
  nightSky.parse(SKIES.night[0])
  view.set_background_color(nightSky)          // until the page has loaded
  view.set_size_request(880, 560)

  view.connect('context-menu', () => true)     // true means "handled", so no menu shows
  view.connect('permission-request', (_, request) => {
    request.deny()
    return true
  })
  view.connect('create', () => null)           // no new windows
  view.connect('decide-policy', (_, decision, type) => {
    if (type === WebKit.PolicyDecisionType.RESPONSE) return false
    if (type === WebKit.PolicyDecisionType.NAVIGATION_ACTION) {
      const address = decision.get_navigation_action().get_request().get_uri()
      if (address.startsWith(HOME)) return false
    }
    decision.ignore()
    return true
  })
  return view
}

/// Gives the page one of its own files. Only plain names, so nothing outside the folders can be read.
function answerRequest(request, folders) {
  const name = request.get_path().replace(/^\//, '')
  const isPlainName = /^[\w-]+\.(html|css|js)$/.test(name)
  const places = isPlainName ? folders.map(folder => Gio.File.new_for_path(folder + '/' + name)) : []
  const file = places.find(place => place.query_exists(null))
  if (!file) {
    request.finish_error(new GLib.Error(Gio.IOErrorEnum, Gio.IOErrorEnum.NOT_FOUND, 'No such page'))
    return
  }
  const [, data] = file.load_contents(null)
  const stream = Gio.MemoryInputStream.new_from_bytes(new GLib.Bytes(data))
  request.finish(stream, data.length, TYPES[name.split('.')[1]])
}

// ---- pictures of apps

const ICON_SIZE = 192
const BIGGEST_ICON = 2e6                       // bytes

/// Pictures only for what may end up on the bunny.
function addPictures(readings, apps) {
  apps.forEach((app, i) => {
    const isBig = app.memory > 100e6 || app.cores > 0.5
    if (app.id && app.info && isBig) readings.apps[i].icon = pictureOf(app.info)
  })
}

/// An app's icon as the page can show it, or null.
function pictureOf(info) {
  try {
    const icon = info.get_icon()
    if (!icon) return null
    const theme = Gtk.IconTheme.get_for_display(Gdk.Display.get_default())
    const found = theme.lookup_by_gicon(icon, ICON_SIZE, 1, Gtk.TextDirection.NONE, 0)
    const file = found.get_file()
    const path = file && file.get_path()
    if (!path) return null
    let type = null
    if (path.endsWith('.png')) type = 'image/png'
    if (path.endsWith('.svg')) type = 'image/svg+xml'
    if (!type) return null
    const [, data] = file.load_contents(null)
    if (data.length > BIGGEST_ICON) return null
    return `data:${type};base64,${GLib.base64_encode(data)}`
  } catch {
    return null
  }
}

// Real apps that can stand in for the made-up ones, best first.
const EXAMPLE_APPS = {
  'example.browser': ['firefox', 'firefox_firefox', 'org.mozilla.firefox', 'firefox-esr'],
  'example.photos': ['org.gnome.Loupe', 'org.gnome.eog', 'org.gnome.Shotwell', 'org.kde.gwenview'],
  'example.music': ['org.gnome.Rhythmbox3', 'rhythmbox', 'org.gnome.Music', 'org.kde.elisa'],
  'example.notes': ['org.gnome.TextEditor', 'org.gnome.gedit', 'org.kde.kwrite', 'org.kde.kate'],
}
function exampleIcons() {
  const all = installed()
  const icons = {}
  for (const [id, names] of Object.entries(EXAMPLE_APPS)) {
    const info = all.id(names)
    if (info) icons[id] = pictureOf(info)
  }
  return icons
}

// ---- saving the answer as a picture

const isPng = data => data.length >= 8 && data[0] === 0x89 && data[1] === 0x50
let openChooser = null                         // kept here, or it would be tidied away while it is open

/// Asks where to save it, and says with `said` whether that worked.
function save(window, png, said) {
  let data
  try {
    data = GLib.base64_decode(png)
  } catch {
    return
  }
  if (!isPng(data)) return

  const chooser = new Gtk.FileChooserNative({
    title: 'Save as image',
    transient_for: window,
    modal: true,
    action: Gtk.FileChooserAction.SAVE,
    accept_label: 'Save',
    cancel_label: 'Cancel',
  })
  chooser.set_current_name('Laptop check.png')
  const pictures = GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_PICTURES)
  try {
    chooser.set_current_folder(Gio.File.new_for_path(pictures || GLib.get_home_dir()))
  } catch {}
  openChooser = chooser
  chooser.connect('response', (_, answer) => {
    openChooser = null
    if (answer !== Gtk.ResponseType.ACCEPT) return
    try {
      const replace = Gio.FileCreateFlags.REPLACE_DESTINATION
      chooser.get_file().replace_contents(data, null, false, replace, null)
      said('Saved.')
    } catch {
      said('The picture could not be saved there.')
    }
  })
  chooser.show()
}
