// Turns what Linux writes in /proc and elsewhere into plain values.
// Nothing here reads a file, so all of it can be tested on any computer.

const KB = 1024

/// /proc/<pid>/stat, about one process.
/// The name is in brackets and may itself hold spaces and brackets, so it ends at the last one.
export function stat(text) {
  const open = text.indexOf('(')
  const end = text.lastIndexOf(')')
  if (open < 0 || end < open) return null
  const fields = text.slice(end + 2).split(' ')
  return {
    pid: parseInt(text),
    comm: text.slice(open + 1, end),           // the short name, cut at 15 letters
    state: fields[0],
    ppid: +fields[1],                          // the process that started it
    tty: +fields[4],                           // the terminal it runs in, or 0
    ticks: +fields[11] + +fields[12],          // processor time used
    start: +fields[19],                        // when it began
  }
}

// The number on a line such as "MemTotal:   8000 kB".
function numberAfter(name, text) {
  const match = text.match(new RegExp('^' + name + ':\\s+(\\d+)', 'm'))
  return match ? +match[1] : null
}

/// /proc/<pid>/status: who owns a process, and the memory only it uses.
/// Shared libraries and cached files are left out.
export const status = text => ({
  uid: numberAfter('Uid', text),
  memory: (numberAfter('RssAnon', text) || 0) * KB,
})

/// /proc/meminfo
export function meminfo(text) {
  const total = numberAfter('MemTotal', text)
  const available = numberAfter('MemAvailable', text)
  if (!total || available === null) return null
  return { totalBytes: total * KB, availableBytes: available * KB }
}

/// /proc/stat: the time the processor spent, and how much of it was idle.
export function cpu(text) {
  const match = text.match(/^cpu +(.+)$/m)
  if (!match) return null
  // user nice system idle iowait irq softirq steal. Guest time comes after, and is already inside user.
  const times = match[1].split(' ').map(Number)
  const [, , , idle, waitingForDisk] = times
  return {
    idle: idle + (waitingForDisk || 0),
    all: times.slice(0, 8).reduce((sum, time) => sum + time, 0),
    cores: (text.match(/^cpu\d+ /gm) || []).length,
  }
}

/// /proc/vmstat: pages moved in and out of swap since the start.
export function swapped(text) {
  const pagesIn = text.match(/^pswpin (\d+)$/m)
  const pagesOut = text.match(/^pswpout (\d+)$/m)
  return pagesIn && pagesOut ? +pagesIn[1] + +pagesOut[1] : null
}

/// /proc/pressure/memory: microseconds in which at least one program stood still, waiting for memory.
export function waited(text) {
  const match = text.match(/^some .*total=(\d+)/m)
  return match ? +match[1] : null
}

/// /proc/cpuinfo: a short name for the processor.
export function chip(text) {
  const match = text.match(/^model name\s*:\s*(.+)$/m)
  if (!match) return null
  return match[1]
    .replace(/\s@.*$/, '')                     // "@ 1.90GHz"
    .replace(/\((R|TM)\)/gi, '')
    .replace(/ (CPU|Processor)\b/g, '')
    .replace(/ \d+-Core$/, '')
    .replace(/\s+/g, ' ')
    .trim()
}

/// /proc/<pid>/cgroup: the systemd unit a process runs in.
/// Desktops start every app in its own, which keeps an app and all its helpers together.
export function unit(cgroup) {
  const newStyle = cgroup.match(/^0::(.*)$/m)
  const [, path] = newStyle || cgroup.match(/^1:name=systemd:(.*)$/m) || []
  if (!path) return { path: '', name: '', ids: [] }
  const parts = path.split('/').filter(Boolean)
  const last = parts.reverse().find(part => /\.(scope|service)$/.test(part)) || ''
  // systemd writes a "-" inside a name as "\x2d".
  const name = last.replace(/\\x([0-9a-f]{2})/g, (_, hex) => String.fromCharCode(parseInt(hex, 16)))
  return { path, name, autostart: /@autostart\.service$/.test(name), ids: appIds(name) }
}

/// The app's .desktop name, from unit names such as app-gnome-org.gnome.TextEditor-4242.scope.
/// Best guess first.
function appIds(unitName) {
  const name = unitName.replace(/\.(scope|service)$/, '')
  if (/^vte-spawn-/.test(name)) return []      // something typed in a terminal
  const snap = name.match(/^snap\.([^.]+)\.([^.]+?)(-[0-9a-f-]{36}|-\d+)?$/)
  if (snap) return [`${snap[1]}_${snap[2]}`]
  const bus = name.match(/^dbus-:[\d.]+-(.+?)@.*$/)
  if (bus) return [bus[1]]
  if (!name.startsWith('app-')) return []

  const app = name
    .slice('app-'.length)
    .replace(/@.*$/, '')
    .replace(/-(\d+|[0-9a-f]{8,})$/, '')       // the number that makes it unique
  const withoutFirst = app.replace(/^[^-]+-/, '')
  if (withoutFirst === app) return [app]
  // The first word is usually the desktop that started it, but it can also be part of the name.
  const isDesktop = /^(gnome|flatpak|KDE|kde|xfce|cosmic|Hyprland|niri)-/.test(app)
  return isDesktop ? [withoutFirst, app] : [app, withoutFirst]
}

// ---- answers from outside a Flatpak's box, see host.mjs

/// Takes one long answer apart into the files it was made from: "/proc/42/stat" and its text.
export function programFiles(answer) {
  const files = new Map()
  const [stats = '', statuses = '', groups = '', programs = '', commands = ''] = answer.split('\x01')
  for (const line of stats.split('\n')) {
    if (/^\d+ \(/.test(line)) files.set(`/proc/${parseInt(line)}/stat`, line)
  }
  // Lines such as "42/status:Uid: 1000".
  for (const line of (statuses + '\n' + groups).split('\n')) {
    const [, name, text] = line.match(/^(\d+\/(?:status|cgroup)):(.*)$/) || []
    if (!name) continue
    const path = '/proc/' + name
    files.set(path, (files.get(path) || '') + text + '\n')
  }
  // "... 42/exe -> /usr/bin/python3"
  for (const [, pid, target] of programs.matchAll(/ (\d+)\/exe -> (.*)$/gm)) {
    files.set(`/proc/${pid}/exe`, target)
  }
  // The words of a command line end with a zero byte, here and in the real file.
  for (const word of commands.split('\0')) {
    const [, pid, text] = word.match(/^\s*(\d+)\/cmdline:([^]*)$/) || []
    if (!pid) continue
    const path = `/proc/${pid}/cmdline`
    files.set(path, (files.get(path) || '') + text + '\0')
  }
  return files
}

/// The answers of `df -Pk` and /proc/mounts.
export function disks(table, mounts = '') {
  const readOnly = new Set()
  for (const line of mounts.split('\n')) {
    const [, place, , options = ''] = line.split(' ')
    if (options.split(',').includes('ro')) readOnly.add(place)
    else readOnly.delete(place)                // a later mount covers an earlier one
  }
  return [...table.matchAll(/\s(\d+)\s+\d+\s+(\d+)\s+\d+%\s+(\/.*)$/gm)].map(([, size, free, place]) => ({
    totalBytes: size * KB,
    freeBytes: free * KB,
    isReadOnly: readOnly.has(place),
  }))
}

// ---- what a program is

/// Programs that only run another one. "python3" says little, so its script is named instead.
const RUNNERS = /^(python[\d.]*|node|nodejs|ruby|perl|java|php[\d.]*|bash|sh|gjs(-console)?|electron[\d]*)$/
export const isRunner = name => RUNNERS.test(name)

/// The script in a command line, such as train.py.
export function script(args) {
  const isScript = arg => /\.(py|js|mjs|cjs|rb|pl|jar|php|sh)$/.test(arg) && !arg.startsWith('-')
  const path = args.slice(1).find(isScript)
  return path ? path.slice(path.lastIndexOf('/') + 1) : null
}

/// Browsers put every page in a process of its own.
export function isPage(args) {
  const inChrome = args.includes('--type=renderer') && !args.includes('--extension-process')
  const inFirefox = args.includes('-contentproc') && args[args.length - 1] === 'tab'
  return inChrome || inFirefox
}

// Work the system does by itself. The names are cut at 15 letters, the way Linux gives them.
const CHORES = {
  indexing: [
    'localsearch-3', 'localsearch-ext', 'tracker-miner-f', 'tracker-extract',
    'baloo_file', 'baloo_file_extr', 'baloorunner',
    'updatedb', 'plocate-build', 'updatedb.plocat',
  ],
  scanning: ['clamd', 'clamscan', 'clamdscan', 'freshclam', 'clamonacc'],
  updating: [
    'apt', 'apt-get', 'apt.systemd.dai', 'dpkg', 'dpkg-deb', 'unattended-upgr', 'packagekitd',
    'dnf', 'dnf5', 'dnf5daemon-serv', 'dnf-automatic', 'rpm', 'pacman', 'zypper',
    'snapd', 'flatpak-system-', 'fwupd', 'update-initramf', 'dracut',
  ],
}
export const chore = comm => Object.keys(CHORES).find(kind => CHORES[kind].includes(comm)) || null

const BROWSER_NAMES = [
  'firefox', 'chrome', 'chromium', 'brave', 'vivaldi', 'opera', 'msedge', 'microsoft-edge',
  'epiphany', 'librewolf', 'zen', 'floorp', 'waterfox',
]
const BROWSERS = new RegExp(`(^|[._/-])(${BROWSER_NAMES.join('|')})([._/-]|$)`, 'i')
export const isBrowser = (...names) => names.some(name => name && BROWSERS.test(name))
