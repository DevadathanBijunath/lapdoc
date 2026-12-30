// Turning what Linux writes in /proc and elsewhere into plain values. Nothing here reads a file, so it can be tested anywhere.

/// /proc/<pid>/stat. The name is in brackets and may itself hold spaces and brackets, so it ends at the last one.
export function stat(text) {
  const open = text.indexOf('('), end = text.lastIndexOf(')')
  if (open < 0 || end < open) return null
  const f = text.slice(end + 2).split(' ')
  return { pid: parseInt(text), comm: text.slice(open + 1, end), state: f[0], ppid: +f[1], tty: +f[4], ticks: +f[11] + +f[12], start: +f[19] }
}
const line = (text, name) => { const m = text.match(new RegExp('^' + name + ':\\s+(\\d+)', 'm')); return m ? +m[1] : null }

/// Memory only this process uses, and who owns it. Shared libraries and cached files are left out.
export const status = text => ({ uid: line(text, 'Uid'), memory: (line(text, 'RssAnon') || 0) * 1024 })

export function meminfo(text) {
  const total = line(text, 'MemTotal'), available = line(text, 'MemAvailable')
  return total && available !== null ? { totalBytes: total * 1024, availableBytes: available * 1024 } : null
}
/// Time the processor spent, and how much of it was idle.
export function cpu(text) {
  const m = text.match(/^cpu +(.+)$/m)
  if (!m) return null
  const f = m[1].split(' ').map(Number)      // user nice system idle iowait irq softirq steal; guest time is already inside user
  return { idle: f[3] + (f[4] || 0), all: f.slice(0, 8).reduce((a, b) => a + b, 0), cores: (text.match(/^cpu\d+ /gm) || []).length }
}
/// Pages moved in and out of swap since the start.
export function swapped(text) {
  const i = text.match(/^pswpin (\d+)$/m), o = text.match(/^pswpout (\d+)$/m)
  return i && o ? +i[1] + +o[1] : null
}
/// Microseconds in which at least one program stood still, waiting for memory.
export function waited(text) { const m = text.match(/^some .*total=(\d+)/m); return m ? +m[1] : null }

export function chip(text) {
  const m = text.match(/^model name\s*:\s*(.+)$/m)
  return m ? m[1].replace(/\s@.*$/, '').replace(/\((R|TM)\)/gi, '').replace(/ (CPU|Processor)\b/g, '').replace(/ \d+-Core$/, '').replace(/\s+/g, ' ').trim() : null
}

/// The systemd unit a process runs in. Desktops start every app in its own, which keeps an app and all its helpers together.
export function unit(cgroup) {
  const path = (cgroup.match(/^0::(.*)$/m) || cgroup.match(/^1:name=systemd:(.*)$/m) || [])[1]
  if (!path) return { path: '', name: '', ids: [] }
  const parts = path.split('/').filter(Boolean), last = [...parts].reverse().find(p => /\.(scope|service)$/.test(p)) || ''
  const plain = last.replace(/\\x([0-9a-f]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16)))
  return { path, name: plain, autostart: /@autostart\.service$/.test(plain), ids: appIds(plain) }
}
/// The app's .desktop name, from names such as app-gnome-org.gnome.TextEditor-4242.scope. Best guess first.
function appIds(name) {
  let s = name.replace(/\.(scope|service)$/, '')
  if (/^vte-spawn-/.test(s)) return []      // something typed in a terminal
  const snap = s.match(/^snap\.([^.]+)\.([^.]+?)(-[0-9a-f-]{36}|-\d+)?$/)
  if (snap) return [`${snap[1]}_${snap[2]}`]
  const bus = s.match(/^dbus-:[\d.]+-(.+?)@.*$/)
  if (bus) return [bus[1]]
  if (!s.startsWith('app-')) return []
  s = s.slice(4).replace(/@.*$/, '').replace(/-(\d+|[0-9a-f]{8,})$/, '')
  const rest = s.replace(/^[^-]+-/, '')
  return rest === s ? [s] : /^(gnome|flatpak|KDE|kde|xfce|cosmic|Hyprland|niri)-/.test(s) ? [rest, s] : [s, rest]
}

/// What a program should be called. "python3" says little, so its script is named instead.
const RUNNERS = /^(python[\d.]*|node|nodejs|ruby|perl|java|php[\d.]*|bash|sh|gjs(-console)?|electron[\d]*)$/
export const isRunner = name => RUNNERS.test(name)
export function script(args) {
  const a = args.slice(1).find(x => /\.(py|js|mjs|cjs|rb|pl|jar|php|sh)$/.test(x) && !x.startsWith('-'))
  return a ? a.slice(a.lastIndexOf('/') + 1) : null
}
/// Browsers put every page in a process of its own.
export const isPage = args => (args.includes('--type=renderer') && !args.includes('--extension-process')) || (args.includes('-contentproc') && args[args.length - 1] === 'tab')

const CHORES = {
  indexing: ['localsearch-3', 'localsearch-ext', 'tracker-miner-f', 'tracker-extract', 'baloo_file', 'baloo_file_extr', 'baloorunner', 'updatedb', 'plocate-build', 'updatedb.plocat'],
  scanning: ['clamd', 'clamscan', 'clamdscan', 'freshclam', 'clamonacc'],
  updating: ['apt', 'apt-get', 'apt.systemd.dai', 'dpkg', 'dpkg-deb', 'unattended-upgr', 'packagekitd', 'dnf', 'dnf5', 'dnf5daemon-serv', 'dnf-automatic', 'rpm', 'pacman', 'zypper', 'snapd', 'flatpak-system-', 'fwupd', 'update-initramf', 'dracut'],
}
export const chore = comm => Object.keys(CHORES).find(k => CHORES[k].includes(comm)) || null

const BROWSERS = /(^|[._/-])(firefox|chrome|chromium|brave|vivaldi|opera|msedge|microsoft-edge|epiphany|librewolf|zen|floorp|waterfox)([._/-]|$)/i
export const isBrowser = (...names) => names.some(n => n && BROWSERS.test(n))
