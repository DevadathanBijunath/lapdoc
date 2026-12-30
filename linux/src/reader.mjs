// Reads the computer. Read only: files under /proc and /sys, the list of apps, and the list of open windows. Nothing needs a password.
// A reading that fails is null, which the rules treat as "couldn't check", never as fine.
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import * as P from './parse.mjs'
import * as Desktop from './desktop.mjs'
import { Display } from './x11.mjs'

const text = path => { try { return new TextDecoder().decode(GLib.file_get_contents(path)[1]) } catch { return null } }
const read = (path, f) => { const t = text(path); return t === null ? null : f(t) }
const link = path => { try { return GLib.file_read_link(path) } catch { return null } }
const names = path => { const out = []; try { const all = Gio.File.new_for_path(path).enumerate_children('standard::name', Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, null); for (let f; (f = all.next_file(null));) out.push(f.get_name()); all.close(null) } catch { } return out }
export const pause = ms => new Promise(done => GLib.timeout_add(GLib.PRIORITY_DEFAULT, ms, () => { done(); return GLib.SOURCE_REMOVE }))

const PAGE = read('/proc/self/smaps', t => { const m = t.match(/^KernelPageSize:\s+(\d+) kB/m); return m && +m[1] * 1024 }) || 4096
const me = +(link('/proc/self') || 0), TICKS = 100      // the kernel always reports in hundredths of a second

/// Ubuntu 24.04 and later stop the web view's sandbox, unless the app was installed with a permission for it.
export const sandboxBlocked = () => read('/proc/sys/kernel/apparmor_restrict_unprivileged_userns', t => t.trim()) === '1' && /^unconfined\s*$/.test((text('/proc/self/attr/current') || '').replace(/\0/g, ''))

/// Watches for six seconds and calls `beat` thirty times on the way. Returns the readings, and the apps behind them.
export async function measure(beat) {
  const began = GLib.get_monotonic_time(), before = processes(), cpu0 = read('/proc/stat', P.cpu), hot0 = heldBack(), wait0 = read('/proc/pressure/memory', P.waited)
  let cpu = cpu0, moved = read('/proc/vmstat', P.swapped), at = GLib.get_monotonic_time()
  const start = at, traffic = []
  for (let i = 1; i <= 30; i++) {
    await pause(Math.max(1, (start + i * 200000 - GLib.get_monotonic_time()) / 1000))
    const now = read('/proc/stat', P.cpu), pages = read('/proc/vmstat', P.swapped), t = GLib.get_monotonic_time()
    const rate = moved === null || pages === null ? null : (pages - moved) * PAGE / ((t - at) / 1e6)
    if (rate !== null) traffic.push(rate)
    beat({ kind: 'beat', busy: share(cpu, now), traffic: rate, freeBytes: i === 8 ? (disk() || {}).freeBytes || null : null })
    cpu = now; moved = pages; at = t
  }
  const seconds = (GLib.get_monotonic_time() - began) / 1e6, busy = share(cpu0, cpu), hot = heldBack(), wait = read('/proc/pressure/memory', P.waited)
  const apps = group(before, processes(), seconds), memory = read('/proc/meminfo', P.meminfo)
  return {
    apps,
    readings: {
      memory: memory && { ...memory, trafficBytesPerSecond: middle(traffic), waiting: wait0 === null || wait === null ? null : Math.min(1, (wait - wait0) / 1e6 / seconds), low: false },
      cpu: busy === null ? null : { cores: cpu.cores, busy },
      apps: apps && apps.map(a => ({ id: a.id, name: a.name, kind: a.kind, coresUsed: a.cores, memoryBytes: a.memory, pageProcesses: a.pages, canClose: a.id ? a.canClose : undefined, quits: a.quit ? true : undefined })),
      disk: disk(),
      // A processor holds itself back for a blink now and then. Only a tenth of the time or more counts.
      slowedByHeat: hot0 === null || hot === null ? null : (hot - hot0) / 1000 / seconds >= 0.1,
      batterySaver: Desktop.powerSaver(),
      uptimeDays: read('/proc/uptime', t => parseFloat(t) / 86400),
      startupApps: Desktop.startupApps(),
      machine: read('/proc/cpuinfo', t => { const chip = P.chip(t); return chip ? { chip } : null }),
      seconds,
    },
  }
}
const share = (a, b) => a && b && b.all > a.all ? Math.max(0, Math.min(1, 1 - (b.idle - a.idle) / (b.all - a.all))) : null
/// The middle one of whole seconds, so one short burst doesn't decide the answer.
function middle(list) {
  const s = []; for (let i = 0; i + 5 <= list.length; i += 5) s.push(list.slice(i, i + 5).reduce((a, b) => a + b, 0) / 5)
  return s.length ? s.sort((a, b) => a - b)[s.length >> 1] : null
}
/// Milliseconds the hottest core has held itself back. Only Intel processors report it.
function heldBack() {
  const t = names('/sys/devices/system/cpu').filter(n => /^cpu\d+$/.test(n)).map(n => read(`/sys/devices/system/cpu/${n}/thermal_throttle/package_throttle_total_time_ms`, Number)).filter(v => v !== null && !isNaN(v))
  return t.length ? Math.max(...t) : null
}
/// The fuller of the places people write to. Systems with a read-only root always show that one as full.
function disk() {
  let least = null
  for (const place of [GLib.get_home_dir(), '/var', '/']) try {
    const i = Gio.File.new_for_path(place).query_filesystem_info('filesystem::size,filesystem::free,filesystem::readonly,filesystem::type', null)
    const d = { totalBytes: i.get_attribute_uint64('filesystem::size'), freeBytes: i.get_attribute_uint64('filesystem::free') }
    if (i.get_attribute_boolean('filesystem::readonly') || d.totalBytes < 2e9) continue
    if (!least || d.freeBytes < least.freeBytes) least = d
  } catch { }
  return least
}

// ---- apps

function processes() {
  const all = new Map()
  for (const n of names('/proc')) if (/^\d+$/.test(n)) { const s = read(`/proc/${n}/stat`, P.stat); if (s) all.set(+n, s) }
  return all.size ? all : null
}
const SYSTEM = /^(gnome-shell|gnome-session.*|plasmashell|kwin_.*|ksmserver|kded\d|Xorg|Xwayland|xfwm4|xfce4-(session|panel|notifyd)|xfdesktop|xfsettingsd|cinnamon|muffin|marco|mate-(panel|session)|openbox|sway|Hyprland|niri|cosmic-.*|pipewire.*|wireplumber|pulseaudio|dbus-.*|systemd.*|\(sd-pam\)|gvfs.*|ibus-.*|fcitx5|at-spi.*|xdg-.*|gsd-.*|evolution-.*|gnome-keyring-d|goa-.*|dconf-service)$/
const SHARED = /^\/(usr\/)?(local\/)?(s?bin|libexec|lib|lib64|games)$/, folder = path => path.slice(0, path.lastIndexOf('/')), file = path => path.slice(path.lastIndexOf('/') + 1)

function group(before, now, seconds) {
  if (!before || !now) return null
  const uid = read('/proc/self/status', P.status).uid, known = Desktop.installed(), byPid = new Map(), groups = new Map()
  const args = pid => read(`/proc/${pid}/cmdline`, t => t.split('\0').filter(Boolean)) || []
  for (const p of now.values()) {
    const s = read(`/proc/${p.pid}/status`, P.status); if (!s) continue
    Object.assign(p, s, { unit: read(`/proc/${p.pid}/cgroup`, P.unit) || P.unit(''), path: s.uid === uid ? (link(`/proc/${p.pid}/exe`) || '').replace(/ \(deleted\)$/, '') : '' })
  }
  const within = (p, pid) => { for (let i = 0; p && i < 40; i++, p = now.get(p.ppid)) if (p.pid === pid) return true; return false }
  // The process a helper belongs to: a parent running the same program, or one from the same folder of its own. Web views belong to whoever started them.
  const top = p => {
    for (let i = 0; i < 20; i++) {
      const up = now.get(p.ppid); if (!up || up.uid !== uid || !up.path || !p.path) break
      const web = /WebKit(Web|Network|GPU)Process$|\/bwrap$|xdg-dbus-proxy$/.test(p.path)
      if (!web && !(up.path === p.path && !P.isRunner(file(p.path))) && !(folder(up.path) === folder(p.path) && !SHARED.test(folder(p.path)))) break
      p = up
    }
    return p
  }
  for (const p of now.values()) {
    if (p.uid === undefined || p.uid === null || within(p, me)) continue      // gone meanwhile, or LapDoc itself
    let key, make; const kind = P.chore(p.comm), was = before.get(p.pid)
    const kernel = p.ppid === 2 || p.pid === 2, info = p.uid === uid && !p.tty ? known.id(p.unit.ids) : null
    if (kind) { key = 'chore:' + kind; make = { kind, name: p.comm } }
    else if (kernel) { const n = p.comm.replace(/[/:\d].*$/, ''); key = 'kernel:' + n; make = { kind: 'system', name: n } }
    else if (p.uid !== uid) { key = `other:${p.uid}:${p.comm}`; make = { kind: /docker|libpod|containerd|lxc|kubepods/.test(p.unit.path) ? 'tool' : 'system', name: p.comm } }
    else if (SYSTEM.test(p.comm)) { key = 'system:' + p.comm; make = { kind: 'system', name: p.comm } }
    else if (info) { key = 'app:' + info.get_id(); make = { kind: 'tool', info, background: p.unit.autostart } }
    else {
      const t = top(p), program = t.path ? file(t.path) : t.comm, script = P.isRunner(program) ? P.script(args(t.pid)) : null
      key = `program:${t.path || t.comm}:${script || ''}`; make = { kind: 'tool', name: script || program, path: script ? null : t.path, typed: !!t.tty }
    }
    let g = groups.get(key)
    if (!g) groups.set(key, g = { key, id: null, info: null, path: null, windows: [], pids: new Map(), cores: 0, memory: 0, pages: 0, canClose: false, quit: null, ...make })
    g.cores += was && was.start === p.start ? Math.max(0, p.ticks - was.ticks) / TICKS / seconds : 0
    g.memory += p.memory; g.pids.set(p.pid, p.start); byPid.set(p.pid, g)
  }

  let screen = null, windows = null
  try { screen = Display.open(); windows = screen && screen.windows() } catch { } finally { screen && screen.close() }
  for (const w of windows || []) {
    const g = byPid.get(w.pid); if (!g || g.kind === 'system' || g.key.startsWith('chore:') || g.key.startsWith('other:')) continue
    g.windows.push(w.window); g.info ||= known.window(w.names)
  }
  // Under Wayland no app may see the others' windows. An app the desktop started counts as open, as long as it isn't a background one.
  const blind = !windows || GLib.getenv('XDG_SESSION_TYPE') === 'wayland' || !!GLib.getenv('WAYLAND_DISPLAY')
  for (const g of groups.values()) {
    if (g.kind !== 'tool') continue
    if (!g.info && !g.typed) g.info = known.program(g.path)
    if (g.info) g.name = g.info.get_display_name() || g.name
    if (!g.windows.length && !(blind && g.info && g.info.should_show() && !g.background)) continue
    g.id = g.key; g.kind = P.isBrowser(g.path, g.info && g.info.get_id()) ? 'browser' : 'app'
    if (g.kind === 'browser') g.pages = [...g.pids.keys()].filter(pid => P.isPage(args(pid))).length
    if (g.windows.length) g.canClose = true
    else if (g.memory > 100e6 || g.cores > 0.5) { g.quit = g.info && Desktop.quitter(g.info.get_id().replace(/\.desktop$/, ''), g.pids); g.canClose = !!g.quit }
  }
  return [...groups.values()]
}

// ---- asking an app to close. There is no stronger option on purpose.

const running = a => [...a.pids].some(([pid, start]) => (read(`/proc/${pid}/stat`, P.stat) || {}).start === start)

/// closed, background (no window, still running), open, refused (it couldn't be asked) or gone (it wasn't open any more).
export async function close(a) {
  if (!running(a)) return 'gone'
  const look = f => { let d = null; try { d = Display.open(); return d && f(d) } catch { return null } finally { d && d.close() } }
  // A window's number can pass to another app. Only windows that still belong to this one are asked.
  const mine = d => (d.windows() || []).filter(w => a.windows.includes(w.window) && a.pids.has(w.pid)).map(w => w.window)
  if (a.windows.length) {
    const open = look(mine)
    if (open && !open.length) return 'background'
    if (!look(d => mine(d).map(w => d.askToClose(w)).some(Boolean))) return 'refused'
  } else if (a.quit) { try { a.quit() } catch { if (running(a)) return 'refused' } } else return 'refused'
  for (let i = 0; i < 16; i++) { await pause(500); if (!running(a)) return 'closed' }
  if (!a.windows.length) return 'open'
  const left = look(mine)
  return left && !left.length ? 'background' : 'open'
}
