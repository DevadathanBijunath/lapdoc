// Reads the computer: how busy it is, and what each app uses. rules.js decides what that means.
//
// Read only: files under /proc and /sys, the list of apps, and the list of open windows.
// Nothing needs a password.
// A reading that fails is null, which the rules treat as "couldn't check", never as fine.
//
// Start at measure(). The words "tick", "stat" and so on are explained in parse.mjs.
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'
import * as Parse from './parse.mjs'
import * as Desktop from './desktop.mjs'
import * as Host from './host.mjs'
import { Display } from './x11.mjs'

const BEATS = 30                               // small readings during one check
const BEAT_MICROSECONDS = 200000
const DISK_BEAT = 8                            // the beat that also tells how full the disk is
const TICKS_PER_SECOND = 100                   // the kernel always reports in hundredths of a second
const HEAVY_MEMORY = 100e6                     // bytes. Below both of these an app isn't worth a closer look
const HEAVY_CORES = 0.5

// ---- reading files

function textOf(path) {
  if (Host.isProgramFile(path)) return Host.programFile(path)
  try {
    return new TextDecoder().decode(GLib.file_get_contents(path)[1])
  } catch {
    return null
  }
}
/// Reads a file and gives its text to `parse`. null when it can't be read.
function read(path, parse) {
  const text = textOf(path)
  return text === null ? null : parse(text)
}
function linkTarget(path) {
  if (Host.isProgramFile(path)) return Host.programFile(path)
  try {
    return GLib.file_read_link(path)
  } catch {
    return null
  }
}
function namesIn(folder) {
  const names = []
  try {
    const flags = Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS
    const files = Gio.File.new_for_path(folder).enumerate_children('standard::name', flags, null)
    let file
    while ((file = files.next_file(null))) names.push(file.get_name())
    files.close(null)
  } catch {}
  return names
}

export const pause = milliseconds => new Promise(done => {
  GLib.timeout_add(GLib.PRIORITY_DEFAULT, milliseconds, () => {
    done()
    return GLib.SOURCE_REMOVE
  })
})

const PAGE_BYTES = read('/proc/self/smaps', text => {
  const match = text.match(/^KernelPageSize:\s+(\d+) kB/m)
  return match && +match[1] * 1024
}) || 4096
const OWN_PID = Host.isBoxed ? Host.ownPid() : +(linkTarget('/proc/self') || 0)

/// Ubuntu 24.04 and later stop the web view's sandbox, unless the app was installed with a permission for it.
/// A Flatpak and the AppImage bring their own answer to that.
export function sandboxBlocked() {
  if (Host.isBoxed || GLib.getenv('WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS')) return false
  const setting = '/proc/sys/kernel/apparmor_restrict_unprivileged_userns'
  if (read(setting, text => text.trim()) !== '1') return false
  const profile = (textOf('/proc/self/attr/current') || '').replace(/\0/g, '')
  return /^unconfined\s*$/.test(profile)
}

// ---- one check

/// Watches for six seconds and calls `beat` thirty times on the way.
/// Returns the readings, and the apps behind them.
export async function measure(beat) {
  const began = GLib.get_monotonic_time()
  const processesBefore = readProcesses()
  const cpuBefore = read('/proc/stat', Parse.cpu)
  const before = readTotals()
  const { cpu, traffic } = await watch(cpuBefore, beat)
  const seconds = (GLib.get_monotonic_time() - began) / 1e6
  const after = readTotals()

  const apps = groupIntoApps(processesBefore, readProcesses(), seconds)
  const busy = busyShare(cpuBefore, cpu)
  const memory = read('/proc/meminfo', Parse.meminfo)
  const waiting = differenceOf(before.waited, after.waited)
  const heldBack = differenceOf(before.heldBack, after.heldBack)
  return {
    apps,
    readings: {
      memory: memory && {
        ...memory,
        trafficBytesPerSecond: typicalSecond(traffic),
        waiting: waiting === null ? null : Math.min(1, waiting / 1e6 / seconds),
        low: false,
      },
      cpu: busy === null ? null : { cores: cpu.cores, busy },
      apps: apps && apps.map(readingOf),
      disk: readDisk(),
      // A processor holds itself back for a blink now and then. Only a tenth of the time or more counts.
      slowedByHeat: heldBack === null ? null : heldBack / 1000 / seconds >= 0.1,
      batterySaver: Desktop.powerSaver(),
      uptimeDays: read('/proc/uptime', text => parseFloat(text) / 86400),
      startupApps: Desktop.startupApps(),
      machine: read('/proc/cpuinfo', text => {
        const chip = Parse.chip(text)
        return chip ? { chip } : null
      }),
      seconds,
    },
  }
}

/// Counters that only ever go up. What matters is how much, between the start and the end of a check.
const readTotals = () => ({
  heldBack: millisecondsHeldBack(),
  waited: read('/proc/pressure/memory', Parse.waited),
})
const differenceOf = (before, after) => before === null || after === null ? null : after - before

/// The live part of a check, for the graphs. Returns the last processor reading and all the memory traffic.
async function watch(cpu, beat) {
  const traffic = []
  let swapped = read('/proc/vmstat', Parse.swapped)
  let readAt = GLib.get_monotonic_time()
  const start = readAt
  for (let i = 1; i <= BEATS; i++) {
    const next = start + i * BEAT_MICROSECONDS
    await pause(Math.max(1, (next - GLib.get_monotonic_time()) / 1000))
    const cpuNow = read('/proc/stat', Parse.cpu)
    const swappedNow = read('/proc/vmstat', Parse.swapped)
    const now = GLib.get_monotonic_time()
    const pages = differenceOf(swapped, swappedNow)
    const rate = pages === null ? null : pages * PAGE_BYTES / ((now - readAt) / 1e6)
    if (rate !== null) traffic.push(rate)
    const freeBytes = i === DISK_BEAT ? (readDisk() || {}).freeBytes || null : null
    beat({ kind: 'beat', busy: busyShare(cpu, cpuNow), traffic: rate, freeBytes })
    cpu = cpuNow
    swapped = swappedNow
    readAt = now
  }
  return { cpu, traffic }
}

/// What the page is told about an app.
const readingOf = app => ({
  id: app.id,
  name: app.name,
  kind: app.kind,
  coresUsed: app.cores,
  memoryBytes: app.memory,
  pageProcesses: app.pages,
  canClose: app.id ? app.canClose : undefined,
  quits: app.quit ? true : undefined,
})

/// The share of the time the processor was working between two readings, from 0 to 1.
function busyShare(before, after) {
  if (!before || !after || after.all <= before.all) return null
  const idle = (after.idle - before.idle) / (after.all - before.all)
  return Math.max(0, Math.min(1, 1 - idle))
}

/// The middle one of whole seconds, so one short burst doesn't decide the answer.
function typicalSecond(rates) {
  const beatsPerSecond = 1e6 / BEAT_MICROSECONDS
  const seconds = []
  for (let i = 0; i + beatsPerSecond <= rates.length; i += beatsPerSecond) {
    const sum = rates.slice(i, i + beatsPerSecond).reduce((a, b) => a + b, 0)
    seconds.push(sum / beatsPerSecond)
  }
  if (!seconds.length) return null
  seconds.sort((a, b) => a - b)
  return seconds[seconds.length >> 1]
}

/// Milliseconds the hottest core has held itself back since the start. Only Intel processors report it.
function millisecondsHeldBack() {
  const folder = '/sys/devices/system/cpu'
  const times = namesIn(folder)
    .filter(name => /^cpu\d+$/.test(name))
    .map(name => read(`${folder}/${name}/thermal_throttle/package_throttle_total_time_ms`, Number))
    .filter(time => time !== null && !isNaN(time))
  return times.length ? Math.max(...times) : null
}

/// The fuller of the places people write to. Systems with a read-only root always show that one as full.
function readDisk() {
  const places = [GLib.get_home_dir(), '/var', '/']
  const disks = Host.isBoxed ? Host.disks() : places.map(diskAt).filter(Boolean)
  let fullest = null
  for (const { totalBytes, freeBytes, isReadOnly } of disks) {
    const isTiny = totalBytes < 2e9
    if (isReadOnly || isTiny) continue
    if (!fullest || freeBytes < fullest.freeBytes) fullest = { totalBytes, freeBytes }
  }
  return fullest
}
function diskAt(place) {
  try {
    const wanted = 'filesystem::size,filesystem::free,filesystem::readonly,filesystem::type'
    const info = Gio.File.new_for_path(place).query_filesystem_info(wanted, null)
    return {
      totalBytes: info.get_attribute_uint64('filesystem::size'),
      freeBytes: info.get_attribute_uint64('filesystem::free'),
      isReadOnly: info.get_attribute_boolean('filesystem::readonly'),
    }
  } catch {
    return null
  }
}

// ---- from processes to apps
//
// Linux only knows processes, and one app can have fifty. So every process is put into a group first,
// and then each group with a window becomes an app.

/// Every running process by its number, or null.
function readProcesses() {
  const processes = new Map()
  for (const name of Host.isBoxed ? Host.look() : namesIn('/proc')) {
    if (!/^\d+$/.test(name)) continue
    const process = read(`/proc/${name}/stat`, Parse.stat)
    if (process) processes.set(+name, process)
  }
  return processes.size ? processes : null
}

// Parts of the desktop. They are named when busy, but never offered for closing.
const SYSTEM = new RegExp('^(' + [
  'gnome-shell', 'gnome-session.*', 'plasmashell', 'kwin_.*', 'ksmserver', 'kded\\d', 'Xorg', 'Xwayland',
  'xfwm4', 'xfce4-(session|panel|notifyd)', 'xfdesktop', 'xfsettingsd', 'cinnamon', 'muffin', 'marco',
  'mate-(panel|session)', 'openbox', 'sway', 'Hyprland', 'niri', 'cosmic-.*',
  'pipewire.*', 'wireplumber', 'pulseaudio', 'dbus-.*', 'systemd.*', '\\(sd-pam\\)', 'gvfs.*',
  'ibus-.*', 'fcitx5', 'at-spi.*', 'xdg-.*', 'gsd-.*', 'evolution-.*', 'gnome-keyring-d', 'goa-.*',
  'dconf-service',
].join('|') + ')$')
const WEB_VIEW = /WebKit(Web|Network|GPU)Process$|\/bwrap$|xdg-dbus-proxy$/
const SHARED_FOLDER = /^\/(usr\/)?(local\/)?(s?bin|libexec|lib|lib64|games)$/
const CONTAINER = /docker|libpod|containerd|lxc|kubepods/
const KERNEL_PID = 2                           // every part of the kernel is a child of this one

const folderOf = path => path.slice(0, path.lastIndexOf('/'))
const fileOf = path => path.slice(path.lastIndexOf('/') + 1)
const argumentsOf = pid => read(`/proc/${pid}/cmdline`, text => text.split('\0').filter(Boolean)) || []

function groupIntoApps(before, now, seconds) {
  if (!before || !now) return null
  const ownUser = read('/proc/self/status', Parse.status).uid
  const known = Desktop.installed()
  for (const process of now.values()) addDetails(process, ownUser)

  const groups = new Map()
  const groupOfPid = new Map()
  for (const process of now.values()) {
    const isGone = process.uid === undefined || process.uid === null
    const isLapDoc = !isGone && (isWithin(process, OWN_PID, now) || isOwnBox(process))
    if (isGone || isLapDoc) continue
    const { key, ...start } = groupFor(process, now, ownUser, known)
    let group = groups.get(key)
    if (!group) {
      group = {
        key, id: null, info: null, path: null, windows: [], pids: new Map(),
        cores: 0, memory: 0, pages: 0, canClose: false, quit: null,
        ...start,
      }
      groups.set(key, group)
    }
    const earlier = before.get(process.pid)
    const isSame = earlier && earlier.start === process.start      // numbers are used again
    const ticks = isSame ? Math.max(0, process.ticks - earlier.ticks) : 0
    group.cores += ticks / TICKS_PER_SECOND / seconds
    group.memory += process.memory
    group.pids.set(process.pid, process.start)
    groupOfPid.set(process.pid, group)
  }

  const hasWindowList = addWindows(groupOfPid, known)
  for (const group of groups.values()) {
    if (group.kind === 'tool') nameAndJudge(group, known, hasWindowList)
  }
  return [...groups.values()]
}

/// Adds the owner, the memory, the unit and the program to a process.
function addDetails(process, ownUser) {
  const folder = `/proc/${process.pid}`
  const status = read(`${folder}/status`, Parse.status)
  if (!status) return
  const target = status.uid === ownUser ? linkTarget(`${folder}/exe`) || '' : ''
  Object.assign(process, status, {
    unit: read(`${folder}/cgroup`, Parse.unit) || Parse.unit(''),
    path: target.replace(/ \(deleted\)$/, ''),      // its file was replaced by an update
  })
}

/// Whether a process is `pid` or was started by it, however many steps away.
function isWithin(process, pid, all) {
  for (let i = 0; process && i < 40; i++) {
    if (process.pid === pid) return true
    process = all.get(process.ppid)
  }
  return false
}

/// In a Flatpak, LapDoc's web view is started by the system and not by LapDoc.
const isOwnBox = process => Host.isBoxed && process.unit.ids.includes(Host.APP_ID)

/// The process a helper belongs to: a parent running the same program,
/// or one from the same folder of its own.
/// Web views belong to whoever started them.
function mainProcess(process, all, ownUser) {
  for (let i = 0; i < 20; i++) {
    const parent = all.get(process.ppid)
    if (!parent || parent.uid !== ownUser || !parent.path || !process.path) break
    const folder = folderOf(process.path)
    const isSameProgram = parent.path === process.path && !Parse.isRunner(fileOf(process.path))
    const isSameFolder = folderOf(parent.path) === folder && !SHARED_FOLDER.test(folder)
    if (!WEB_VIEW.test(process.path) && !isSameProgram && !isSameFolder) break
    process = parent
  }
  return process
}

/// Which group a process belongs to, and what a new group of that kind starts with.
function groupFor(process, all, ownUser, known) {
  const { comm, uid, unit } = process
  const chore = Parse.chore(comm)
  if (chore) return { key: 'chore:' + chore, kind: chore, name: comm }

  if (process.ppid === KERNEL_PID || process.pid === KERNEL_PID) {
    const name = comm.replace(/[/:\d].*$/, '')      // kworker/3:1 is a kworker
    return { key: 'kernel:' + name, kind: 'system', name }
  }
  if (uid !== ownUser) {
    return { key: `other:${uid}:${comm}`, kind: CONTAINER.test(unit.path) ? 'tool' : 'system', name: comm }
  }
  if (SYSTEM.test(comm)) return { key: 'system:' + comm, kind: 'system', name: comm }

  const info = process.tty ? null : known.id(unit.ids)
  if (info) return { key: 'app:' + info.get_id(), kind: 'tool', info, background: unit.autostart }

  const main = mainProcess(process, all, ownUser)
  const program = main.path ? fileOf(main.path) : main.comm
  const script = Parse.isRunner(program) ? Parse.script(argumentsOf(main.pid)) : null
  return {
    key: `program:${main.path || main.comm}:${script || ''}`,
    kind: 'tool',
    name: script || program,
    path: script ? null : main.path,
    typed: !!main.tty,                         // started by typing it in a terminal
  }
}

/// Gives every open window to its group. Returns whether the list could be read.
function addWindows(groupOfPid, known) {
  let display = null
  let windows = null
  try {
    display = Display.open()
    windows = display && display.windows()
  } catch {
  } finally {
    display && display.close()
  }
  for (const { window, pid, names } of windows || []) {
    const group = groupOfPid.get(pid)
    if (!group || group.kind === 'system' || /^(chore|other):/.test(group.key)) continue
    group.windows.push(window)
    group.info ||= known.window(names)
  }
  return !!windows
}

/// Finds an app's real name, and whether it can be closed. Only a group with an id counts as an open app.
function nameAndJudge(group, known, hasWindowList) {
  if (!group.info && !group.typed) group.info = known.program(group.path)
  const { info } = group
  if (info) group.name = info.get_display_name() || group.name

  // Under Wayland no app may see the others' windows.
  // An app the desktop started counts as open there, as long as it isn't a background one.
  const isWayland = GLib.getenv('XDG_SESSION_TYPE') === 'wayland' || !!GLib.getenv('WAYLAND_DISPLAY')
  const isBlind = !hasWindowList || isWayland
  const hasWindow = group.windows.length > 0
  const isProbablyOpen = isBlind && info && info.should_show() && !group.background
  if (!hasWindow && !isProbablyOpen) return

  group.id = group.key
  group.kind = Parse.isBrowser(group.path, info && info.get_id()) ? 'browser' : 'app'
  if (group.kind === 'browser') {
    group.pages = [...group.pids.keys()].filter(pid => Parse.isPage(argumentsOf(pid))).length
  }
  if (hasWindow) {
    group.canClose = true
  } else if (group.memory > HEAVY_MEMORY || group.cores > HEAVY_CORES) {
    group.quit = info && Desktop.quitter(info.get_id().replace(/\.desktop$/, ''), group.pids)
    group.canClose = !!group.quit
  }
}

// ---- asking an app to close

const CLOSE_LOOKS = 16                         // how often to look whether it has closed
const CLOSE_LOOK_MS = 500

/// The numbers of an app's processes that are still running. A number that passed to another program
/// doesn't count.
function runningIn(app) {
  if (Host.isBoxed) Host.look()
  return [...app.pids].filter(([pid, start]) => {
    const process = read(`/proc/${pid}/stat`, Parse.stat)
    const isDead = !process || /^[ZX]/.test(process.state)      // stopped, and only not tidied up yet
    return !isDead && process.start === start
  }).map(([pid]) => pid)
}
const isRunning = app => runningIn(app).length > 0

/// Runs `look` with the display open. null when there is no display.
function withDisplay(look) {
  let display = null
  try {
    display = Display.open()
    return display && look(display)
  } catch {
    return null
  } finally {
    display && display.close()
  }
}

/// Returns what came of it:
///   closed       it has closed
///   background   its window is gone, but it is still running
///   open         it is still open. It may be asking the person to save
///   refused      it couldn't be asked
///   gone         it wasn't open any more
export async function close(app) {
  if (!isRunning(app)) return 'gone'
  const hasWindows = app.windows.length > 0
  // A window's number can pass to another app. Only windows that still belong to this one are asked.
  const openWindows = display => (display.windows() || [])
    .filter(found => app.windows.includes(found.window) && app.pids.has(found.pid))
    .map(found => found.window)

  if (hasWindows) {
    const open = withDisplay(openWindows)
    if (open && !open.length) return 'background'
    const askAll = display => openWindows(display).map(window => display.askToClose(window)).some(Boolean)
    if (!withDisplay(askAll)) return 'refused'
  } else if (app.quit) {
    try {
      app.quit()
    } catch {
      if (isRunning(app)) return 'refused'
    }
  } else {
    return 'refused'
  }

  for (let i = 0; i < CLOSE_LOOKS; i++) {
    await pause(CLOSE_LOOK_MS)
    if (!isRunning(app)) return 'closed'
  }
  const left = hasWindows ? withDisplay(openWindows) : null
  if (left && !left.length) return 'background'
  app.mayForce = true
  return 'open'
}

// ---- force quit: only after an app was asked to close and is still open, and only when the person says so

const FORCE_LOOKS = 6

/// First the ordinary signal to stop, which lets a program tidy up. A frozen one doesn't hear that,
/// so three seconds later comes the one nothing can ignore.
/// Returns closed, gone (it wasn't running any more), refused (it wasn't asked to close first) or open.
export async function forceQuit(app) {
  if (!runningIn(app).length) return 'gone'
  if (!app.mayForce) return 'refused'
  for (const signal of ['TERM', 'KILL']) {
    const pids = runningIn(app).map(String)
    if (pids.length) Desktop.startProgram(['sh', '-c', 'kill -s "$@"', 'sh', signal, ...pids])
    for (let i = 0; i < FORCE_LOOKS; i++) {
      await pause(CLOSE_LOOK_MS)
      if (!runningIn(app).length) return 'closed'
    }
  }
  return 'open'
}
