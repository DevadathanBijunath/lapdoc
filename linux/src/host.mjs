// Only for the Flatpak version. A Flatpak runs in a box where it can't see other programs.
// It is allowed to run a command outside the box, on the "host". This file asks the host what it needs.
// Everywhere else isBoxed is false, and nothing here is used.
//
// It only reads. The one thing that does more is runOnHost(). It opens your settings, and stops an app
// you chose to force quit.
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import * as Parse from './parse.mjs'

export const APP_ID = 'io.github.devadathanbijunath.LapDoc'
export const isBoxed = GLib.file_test('/.flatpak-info', GLib.FileTest.EXISTS)

const HOME = GLib.get_home_dir()
/// Where the host keeps its .desktop files and icons, as seen from inside the box. A person's own come first.
export const DATA_FOLDERS = [
  HOME + '/.local/share',
  HOME + '/.local/share/flatpak/exports/share',
  '/run/host/usr/local/share',
  '/run/host/usr/share',
  '/var/lib/flatpak/exports/share',
  '/var/lib/snapd/desktop',
]
export const CONFIG_FOLDER = HOME + '/.config'
export const SYSTEM_CONFIG_FOLDERS = ['/run/host/etc/xdg']

// ---- running a command outside the box

const onHost = argv => ['flatpak-spawn', '--host', ...argv]

/// What a small shell script prints, or null.
function ask(script, ...args) {
  try {
    const { STDOUT_PIPE, STDERR_SILENCE } = Gio.SubprocessFlags
    const argv = onHost(['sh', '-c', script, 'sh', ...args])
    const program = Gio.Subprocess.new(argv, STDOUT_PIPE | STDERR_SILENCE)
    const [, output] = program.communicate(null, null)
    return new TextDecoder().decode(output.toArray())
  } catch {
    return null
  }
}

export const hasProgram = name => !!ask('command -v "$1"', name)

export function runOnHost(argv) {
  Gio.Subprocess.new(onHost(argv), Gio.SubprocessFlags.NONE)
}

// ---- running programs

// One command for all of them: asking for each file by itself would take a thousand commands.
// The parts are divided by a character that doesn't appear in these files.
const LIST_PROGRAMS = `
  export LC_ALL=C
  cd /proc
  cat [0-9]*/stat;                                  printf '\\001'
  grep -aE '^(Uid|RssAnon):' [0-9]*/status;         printf '\\001'
  grep -a '' [0-9]*/cgroup;                         printf '\\001'
  ls -l [0-9]*/exe;                                 printf '\\001'
  grep -az '' [0-9]*/cmdline
  true`
let files = new Map()

/// Looks at every running program again. Returns their numbers.
export function look() {
  files = Parse.programFiles(ask(LIST_PROGRAMS) || '')
  return [...files.keys()].filter(path => path.endsWith('/stat')).map(path => path.split('/')[2])
}

export const isProgramFile = path => isBoxed && /^\/proc\/\d+\//.test(path)
/// What a file such as /proc/42/stat said at the last look, or null.
export const programFile = path => files.get(path) ?? null

/// LapDoc's own number outside the box, so that it can leave itself out. The desktop's message bus knows it.
export function ownPid() {
  try {
    const bus = Gio.bus_get_sync(Gio.BusType.SESSION, null)
    const answer = bus.call_sync(
      'org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
      'GetConnectionUnixProcessID', new GLib.Variant('(s)', [bus.get_unique_name()]),
      new GLib.VariantType('(u)'), Gio.DBusCallFlags.NONE, 1000, null,
    )
    return answer.deepUnpack()[0]
  } catch {
    return 0
  }
}

// ---- the disk

/// The size and the free space of the places people write to.
export function disks() {
  const answer = ask('export LC_ALL=C; df -Pk "$HOME" /var /; printf "\\001"; cat /proc/mounts')
  return answer ? Parse.disks(...answer.split('\x01')) : []
}

// ---- installed apps

const ENTRY = 'Desktop Entry'

/// Every installed app. GLib can't list these from inside the box: it leaves out apps whose program it
/// can't find there. So this reads the .desktop files, and answers the same questions GLib's own objects do.
export function installedApps(DesktopAppInfo) {
  const apps = new Map()
  for (const folder of DATA_FOLDERS) {
    for (const path of desktopFiles(folder + '/applications')) {
      const id = path.slice(folder.length + '/applications/'.length).replace(/\//g, '-')
      if (!apps.has(id)) apps.set(id, readApp(id, path, DesktopAppInfo))
    }
  }
  return [...apps.values()].filter(Boolean)
}

function desktopFiles(folder) {
  const found = []
  try {
    const { NONE } = Gio.FileQueryInfoFlags
    const wanted = 'standard::name,standard::type'
    const files = Gio.File.new_for_path(folder).enumerate_children(wanted, NONE, null)
    let file
    while ((file = files.next_file(null))) {
      const path = folder + '/' + file.get_name()
      if (file.get_file_type() === Gio.FileType.DIRECTORY) found.push(...desktopFiles(path))
      else if (path.endsWith('.desktop')) found.push(path)
    }
  } catch {}
  return found
}

function readApp(id, path, DesktopAppInfo) {
  const entry = new GLib.KeyFile()
  const get = key => {
    try {
      return entry.get_string(ENTRY, key)
    } catch {
      return null
    }
  }
  try {
    entry.load_from_file(path, GLib.KeyFileFlags.NONE)
    if (get('Type') !== 'Application' || get('Hidden') === 'true') return null
    const [, command] = GLib.shell_parse_argv(get('Exec'))
    const icon = get('Icon')
    if (icon && icon.startsWith('/usr/')) entry.set_string(ENTRY, 'Icon', '/run/host' + icon)
    // GLib refuses an app whose program isn't in the box. "true" always is, and it is never started.
    entry.set_string(ENTRY, 'Exec', 'true')
    if (get('TryExec')) entry.set_string(ENTRY, 'TryExec', 'true')
    const info = DesktopAppInfo.new_from_keyfile(entry)
    if (!info) return null
    return {
      command,
      get_id: () => id,
      get_executable: () => command[0],
      get_startup_wm_class: () => info.get_startup_wm_class(),
      get_boolean: key => info.get_boolean(key),
      get_display_name: () => info.get_display_name(),
      get_icon: () => info.get_icon(),
      should_show: () => info.should_show(),
    }
  } catch {
    return null
  }
}
