// What the desktop knows about apps: their names, pictures and settings pages. Also how to open those.
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import { isRunner } from './parse.mjs'

// Newer systems moved this class to a place of its own.
let DesktopAppInfo
try { DesktopAppInfo = (await import('gi://GioUnix')).default.DesktopAppInfo } catch { }
DesktopAppInfo ||= Gio.DesktopAppInfo

const base = path => path.slice(path.lastIndexOf('/') + 1)

/// Every installed app, by .desktop name, by window class and by program.
export function installed() {
  const byId = new Map(), byClass = new Map(), byProgram = new Map()
  for (const info of DesktopAppInfo.get_all()) {
    const id = (info.get_id() || '').replace(/\.desktop$/, ''); if (!id) continue
    byId.set(id.toLowerCase(), info)
    const wm = info.get_startup_wm_class(); if (wm) byClass.set(wm.toLowerCase(), info)
    const program = base(info.get_executable() || '')
    if (program && !isRunner(program) && !['env', 'flatpak', 'snap', 'pkexec', 'sudo'].includes(program) && !info.get_boolean('Terminal') && info.should_show() && !byProgram.has(program)) byProgram.set(program, info)
  }
  return {
    id: ids => ids.map(i => byId.get(i.toLowerCase())).find(Boolean) || null,
    window: names => names.map(n => byClass.get(n.toLowerCase()) || byId.get(n.toLowerCase())).find(Boolean) || null,
    program: path => path && byProgram.get(base(path)) || null,
  }
}

const session = () => Gio.bus_get_sync(Gio.BusType.SESSION, null)
const call = (bus, name, path, face, method, args, reply, wait = 400) => bus.call_sync(name, path, face, method, args, reply && new GLib.VariantType(reply), Gio.DBusCallFlags.NO_AUTO_START, wait, null).recursiveUnpack()

/// Many Linux apps let others choose "Quit" in their menu. This finds that, if the app offers it right now and really is the one that is running.
export function quitter(id, pids) {
  if (!/^[\w-]+(\.[\w-]+)+$/.test(id)) return null
  try {
    const bus = session(), path = '/' + id.replace(/\./g, '/').replace(/-/g, '_')
    const [pid] = call(bus, 'org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus', 'GetConnectionUnixProcessID', new GLib.Variant('(s)', [id]), '(u)')
    if (!pids.has(pid)) return null
    const [[enabled, needs]] = call(bus, id, path, 'org.gtk.Actions', 'Describe', new GLib.Variant('(s)', ['quit']), '((bgav))')
    if (!enabled || needs) return null
    return () => { call(bus, id, path, 'org.gtk.Actions', 'Activate', new GLib.Variant('(sava{sv})', ['quit', [], {}]), null, 3000) }
  } catch { return null }
}

/// The power mode, from the service behind the switch in Settings. null when there is none.
export function powerSaver() {
  for (const [name, path] of [['org.freedesktop.UPower.PowerProfiles', '/org/freedesktop/UPower/PowerProfiles'], ['net.hadess.PowerProfiles', '/net/hadess/PowerProfiles']]) {
    try { return call(Gio.bus_get_sync(Gio.BusType.SYSTEM, null), name, path, 'org.freedesktop.DBus.Properties', 'Get', new GLib.Variant('(ss)', [name, 'ActiveProfile']), '(v)')[0] === 'power-saver' } catch { }
  }
  return null
}

/// Apps set to start when you sign in. Parts of the desktop itself are left out.
export function startupApps() {
  try {
    const seen = new Set(), here = (GLib.getenv('XDG_CURRENT_DESKTOP') || '').split(':'); let n = 0
    for (const [folder, own] of [[GLib.get_user_config_dir(), true], ...GLib.get_system_config_dirs().map(d => [d, false])]) {
      const dir = Gio.File.new_for_path(folder + '/autostart'); if (!dir.query_exists(null)) continue
      const all = dir.enumerate_children('standard::name', Gio.FileQueryInfoFlags.NONE, null); let f
      while ((f = all.next_file(null))) {
        const name = f.get_name(); if (!name.endsWith('.desktop') || seen.has(name)) continue
        seen.add(name)      // a person's own file replaces the system's one of the same name
        const k = new GLib.KeyFile(); try { k.load_from_file(dir.get_child(name).get_path(), GLib.KeyFileFlags.NONE) } catch { continue }
        const flag = (key, or) => { try { return k.get_boolean('Desktop Entry', key) } catch { return or } }, list = key => { try { return k.get_string_list('Desktop Entry', key) } catch { return null } }
        const only = list('OnlyShowIn'), not = list('NotShowIn')
        if (flag('Hidden', false) || !flag('X-GNOME-Autostart-enabled', true) || (only && !only.some(d => here.includes(d))) || (not && not.some(d => here.includes(d)))) continue
        if (!own && (flag('NoDisplay', false) || only)) continue
        n++
      }
    }
    return n
  } catch { return null }
}

// ---- opening the right place

const APPS = {
  taskManager: ['org.gnome.SystemMonitor', 'net.nokyan.Resources', 'io.missioncenter.MissionCenter', 'org.kde.plasma-systemmonitor', 'xfce4-taskmanager', 'mate-system-monitor', 'org.gnome.Usage', 'org.kde.ksysguard', 'lxtask', 'qps', 'cosmic-monitor'],
  storage: ['org.gnome.baobab', 'org.kde.filelight', 'mate-disk-usage-analyzer', 'org.gnome.Usage', 'qdirstat'],
  battery: ['gnome-power-panel', 'kcm_powerdevilprofilesconfig', 'xfce4-power-manager-settings', 'org.cinnamon.Settings'],
  startup: ['gnome-session-properties', 'org.gnome.tweaks', 'kcm_autostart', 'cinnamon-settings-startup', 'mate-session-properties', 'xfce-session-settings'],
}
const COMMANDS = { battery: [['gnome-control-center', 'power'], ['systemsettings', 'kcm_powerdevilprofilesconfig'], ['cosmic-settings', 'power']], startup: [['gnome-control-center', 'applications'], ['systemsettings', 'kcm_autostart']] }
const MISSING = { taskManager: "I couldn't find a system monitor on this PC.", storage: "I couldn't find a disk usage app. Your file manager can show how big a folder is.", battery: 'Look for Power in your settings.', startup: 'Look for startup apps in your settings.', coffee: "I couldn't open your browser." }

/// Opens it and returns null, or returns what to say instead.
export function openPlace(what) {
  if (!Object.hasOwn(MISSING, what)) return null
  if (what === 'coffee') { try { Gio.AppInfo.launch_default_for_uri('https://buymeacoffee.com/devadathanb', null); return null } catch { return MISSING.coffee } }      // only after a click
  const here = GLib.getenv('XDG_CURRENT_DESKTOP') || ''
  for (const argv of COMMANDS[what] || []) if (GLib.find_program_in_path(argv[0]) && (argv[0] !== 'gnome-control-center' || /GNOME|Unity/.test(here))) try { Gio.Subprocess.new(argv, Gio.SubprocessFlags.NONE); return null } catch { }
  for (const id of APPS[what]) { let info; try { info = DesktopAppInfo.new(id + '.desktop') } catch { } if (info) try { if (info.launch([], null)) return null } catch { } }
  return MISSING[what]
}
