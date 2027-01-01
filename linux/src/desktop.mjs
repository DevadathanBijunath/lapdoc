// What the desktop knows about apps: their names, pictures and settings pages. Also how to open those.
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import * as Host from './host.mjs'
import { isRunner } from './parse.mjs'

// Newer systems moved this class to a place of its own.
let DesktopAppInfo
try {
  DesktopAppInfo = (await import('gi://GioUnix')).default.DesktopAppInfo
} catch {}
DesktopAppInfo ||= Gio.DesktopAppInfo

const fileName = path => path.slice(path.lastIndexOf('/') + 1)

// ---- installed apps

// These start other programs, so they say nothing about which app it is.
const STARTERS = ['env', 'flatpak', 'snap', 'pkexec', 'sudo']

const allApps = () => Host.isBoxed ? Host.installedApps(DesktopAppInfo) : Gio.AppInfo.get_all()

/// Every installed app, found by .desktop name, by window class or by program.
export function installed() {
  const byId = new Map()
  const byClass = new Map()
  const byProgram = new Map()
  for (const info of allApps()) {
    const id = (info.get_id() || '').replace(/\.desktop$/, '')
    if (!id) continue
    byId.set(id.toLowerCase(), info)
    const windowClass = info.get_startup_wm_class()
    if (windowClass) byClass.set(windowClass.toLowerCase(), info)
    const program = fileName(info.get_executable() || '')
    if (program && !byProgram.has(program) && isItsOwnProgram(program, info)) byProgram.set(program, info)
  }

  const inClassOrId = name => byClass.get(name.toLowerCase()) || byId.get(name.toLowerCase())
  return {
    id: ids => ids.map(id => byId.get(id.toLowerCase())).find(Boolean) || null,
    window: names => names.map(inClassOrId).find(Boolean) || null,
    program: path => (path && byProgram.get(fileName(path))) || null,
  }
}

function isItsOwnProgram(program, info) {
  if (isRunner(program) || STARTERS.includes(program)) return false
  return !info.get_boolean('Terminal') && info.should_show()
}

// ---- asking other programs, over D-Bus

const sessionBus = () => Gio.bus_get_sync(Gio.BusType.SESSION, null)

/// Calls a method and waits for the answer. Never starts a program that isn't running.
function call(bus, { name, path, group, method, args, reply, wait = 400 }) {
  const replyType = reply && new GLib.VariantType(reply)
  const answer = bus.call_sync(
    name, path, group, method, args, replyType, Gio.DBusCallFlags.NO_AUTO_START, wait, null,
  )
  return answer.recursiveUnpack()
}

/// Many Linux apps let others choose "Quit" in their menu.
/// This finds that, if the app offers it right now and really is the one that is running.
/// Returns a function that does it, or null.
export function quitter(id, pids) {
  if (!/^[\w-]+(\.[\w-]+)+$/.test(id)) return null
  try {
    const bus = sessionBus()
    const [pid] = call(bus, {
      name: 'org.freedesktop.DBus',
      path: '/org/freedesktop/DBus',
      group: 'org.freedesktop.DBus',
      method: 'GetConnectionUnixProcessID',
      args: new GLib.Variant('(s)', [id]),
      reply: '(u)',
    })
    if (!pids.has(pid)) return null

    const actions = {
      name: id,
      path: '/' + id.replace(/\./g, '/').replace(/-/g, '_'),
      group: 'org.gtk.Actions',
    }
    const [[isEnabled, needsMore]] = call(bus, {
      ...actions,
      method: 'Describe',
      args: new GLib.Variant('(s)', ['quit']),
      reply: '((bgav))',
    })
    if (!isEnabled || needsMore) return null
    return () => {
      call(bus, {
        ...actions,
        method: 'Activate',
        args: new GLib.Variant('(sava{sv})', ['quit', [], {}]),
        reply: null,
        wait: 3000,
      })
    }
  } catch {
    return null
  }
}

// ---- settings

// The service behind the power switch in Settings, under its new and its old name.
const POWER_SERVICES = [
  ['org.freedesktop.UPower.PowerProfiles', '/org/freedesktop/UPower/PowerProfiles'],
  ['net.hadess.PowerProfiles', '/net/hadess/PowerProfiles'],
]

/// Whether power saver is on, or null when this computer has no such switch.
export function powerSaver() {
  for (const [name, path] of POWER_SERVICES) {
    try {
      const [profile] = call(Gio.bus_get_sync(Gio.BusType.SYSTEM, null), {
        name,
        path,
        group: 'org.freedesktop.DBus.Properties',
        method: 'Get',
        args: new GLib.Variant('(ss)', [name, 'ActiveProfile']),
        reply: '(v)',
      })
      return profile === 'power-saver'
    } catch {}
  }
  return null
}

/// How many apps are set to start when you sign in, or null. Parts of the desktop itself are left out.
export function startupApps() {
  try {
    const desktops = (GLib.getenv('XDG_CURRENT_DESKTOP') || '').split(':')
    const ownFolder = Host.isBoxed ? Host.CONFIG_FOLDER : GLib.get_user_config_dir()
    const systemFolders = Host.isBoxed ? Host.SYSTEM_CONFIG_FOLDERS : GLib.get_system_config_dirs()
    const folders = [
      { folder: ownFolder, isOwn: true },
      ...systemFolders.map(folder => ({ folder, isOwn: false })),
    ]
    const seen = new Set()
    let count = 0
    for (const { folder, isOwn } of folders) {
      const autostart = Gio.File.new_for_path(folder + '/autostart')
      if (!autostart.query_exists(null)) continue
      const files = autostart.enumerate_children('standard::name', Gio.FileQueryInfoFlags.NONE, null)
      let file
      while ((file = files.next_file(null))) {
        const name = file.get_name()
        if (!name.endsWith('.desktop') || seen.has(name)) continue
        seen.add(name)      // a person's own file replaces the system's one of the same name
        if (startsBySelf(autostart.get_child(name).get_path(), desktops, isOwn)) count++
      }
    }
    return count
  } catch {
    return null
  }
}

function startsBySelf(path, desktops, isOwn) {
  const file = new GLib.KeyFile()
  try {
    file.load_from_file(path, GLib.KeyFileFlags.NONE)
  } catch {
    return false
  }
  const flag = (key, otherwise) => {
    try {
      return file.get_boolean('Desktop Entry', key)
    } catch {
      return otherwise
    }
  }
  const list = key => {
    try {
      return file.get_string_list('Desktop Entry', key)
    } catch {
      return null
    }
  }
  const isHere = desktop => desktops.includes(desktop)
  const onlyIn = list('OnlyShowIn')
  const notIn = list('NotShowIn')
  if (flag('Hidden', false) || !flag('X-GNOME-Autostart-enabled', true)) return false
  if (onlyIn && !onlyIn.some(isHere)) return false
  if (notIn && notIn.some(isHere)) return false
  const isPartOfDesktop = !isOwn && (flag('NoDisplay', false) || onlyIn)
  return !isPartOfDesktop
}

// ---- opening the right place

const COFFEE_PAGE = 'https://buymeacoffee.com/devadathanb'

// Every desktop has its own apps for this. Commands are tried first, then apps by .desktop name.
const COMMANDS = {
  battery: [
    ['gnome-control-center', 'power'],
    ['systemsettings', 'kcm_powerdevilprofilesconfig'],
    ['cosmic-settings', 'power'],
  ],
  startup: [
    ['gnome-control-center', 'applications'],
    ['systemsettings', 'kcm_autostart'],
  ],
}
const APPS = {
  taskManager: [
    'org.gnome.SystemMonitor', 'net.nokyan.Resources', 'io.missioncenter.MissionCenter',
    'org.kde.plasma-systemmonitor', 'xfce4-taskmanager', 'mate-system-monitor', 'org.gnome.Usage',
    'org.kde.ksysguard', 'lxtask', 'qps', 'cosmic-monitor',
  ],
  storage: [
    'org.gnome.baobab', 'org.kde.filelight', 'mate-disk-usage-analyzer', 'org.gnome.Usage', 'qdirstat',
  ],
  battery: [
    'gnome-power-panel', 'kcm_powerdevilprofilesconfig', 'xfce4-power-manager-settings',
    'org.cinnamon.Settings',
  ],
  startup: [
    'gnome-session-properties', 'org.gnome.tweaks', 'kcm_autostart', 'cinnamon-settings-startup',
    'mate-session-properties', 'xfce-session-settings',
  ],
}
// What to say when nothing could be opened.
const MISSING = {
  taskManager: "I couldn't find a system monitor on this PC.",
  storage: "I couldn't find a disk usage app. Your file manager can show how big a folder is.",
  battery: 'Look for Power in your settings.',
  startup: 'Look for startup apps in your settings.',
  coffee: "I couldn't open your browser.",
}

/// Opens it and returns null, or returns what to say instead.
export function openPlace(what) {
  if (!Object.hasOwn(MISSING, what)) return null
  const isOpen = what === 'coffee'
    ? openCoffeePage()      // only after a click
    : (COMMANDS[what] || []).some(runCommand) || APPS[what].some(launchApp)
  return isOpen ? null : MISSING[what]
}

function openCoffeePage() {
  try {
    fromHome(() => Gio.AppInfo.launch_default_for_uri(COFFEE_PAGE, startContext()))
    return true
  } catch {
    return false
  }
}

function runCommand(argv) {
  const [program] = argv
  const isHere = Host.isBoxed ? Host.hasProgram(program) : GLib.find_program_in_path(program)
  if (!isHere) return false
  // GNOME's settings can be installed on another desktop, where they don't work well.
  const isGnome = /GNOME|Unity/.test(GLib.getenv('XDG_CURRENT_DESKTOP') || '')
  if (program === 'gnome-control-center' && !isGnome) return false
  try {
    startProgram(argv)
    return true
  } catch {
    return false
  }
}

function launchApp(id) {
  try {
    if (Host.isBoxed) return launchHostApp(id)
    const info = DesktopAppInfo.new(id + '.desktop')
    return !!info && fromHome(() => info.launch([], startContext()))
  } catch {
    return false
  }
}

function launchHostApp(id) {
  const app = allApps().find(found => found.get_id() === id + '.desktop')
  if (!app) return false
  // Without the places for files, such as %U. Flatpak marks those with @@.
  Host.runOnHost(app.command.filter(word => !/^(%\w|@@u?)$/.test(word)))
  return true
}

// ---- the AppImage
//
// It carries its own copies of GTK and the web view, and AppRun points to them with these settings.
// Other programs must not get them: they would load our copies instead of their own.
const APPIMAGE_SETTINGS = [
  'LD_LIBRARY_PATH', 'GI_TYPELIB_PATH', 'GSETTINGS_SCHEMA_DIR', 'GDK_PIXBUF_MODULE_FILE', 'GIO_MODULE_DIR',
  'GSK_RENDERER', 'WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS', 'WEBKIT_DISABLE_DMABUF_RENDERER',
]
const isAppImage = !!GLib.getenv('LAPDOC_APPIMAGE')

/// Runs `start` from the home folder, so that a started app doesn't keep the AppImage in use.
function fromHome(start) {
  const here = GLib.get_current_dir()
  if (isAppImage) GLib.chdir(GLib.get_home_dir())
  try {
    return start()
  } finally {
    if (isAppImage) GLib.chdir(here)           // the web view needs this folder
  }
}

function startContext() {
  const context = new Gio.AppLaunchContext()
  if (isAppImage) APPIMAGE_SETTINGS.forEach(name => context.unsetenv(name))
  return context
}

export function startProgram(argv) {
  if (Host.isBoxed) return Host.runOnHost(argv)
  const launcher = new Gio.SubprocessLauncher({ flags: Gio.SubprocessFlags.NONE })
  if (isAppImage) APPIMAGE_SETTINGS.forEach(name => launcher.unsetenv(name))
  fromHome(() => launcher.spawnv(argv))
}
