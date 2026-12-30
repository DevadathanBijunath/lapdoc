// The few words of the X11 protocol LapDoc needs: which windows are open, whose they are, and "please close".
// Speaking them directly keeps extra tools off the list of things to install. Under Wayland this sees only the apps that still use X11.
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'

const pad = n => (4 - n % 4) % 4, bytes = s => new TextEncoder().encode(s)
const u16 = n => [n & 255, n >> 8 & 255], u32 = n => [n & 255, n >>> 8 & 255, n >>> 16 & 255, n >>> 24 & 255]

/// Keys for this display from an Xauthority file.
export function cookies(data, display) {
  const out = []; let at = 0
  const field = () => { const n = data[at] << 8 | data[at + 1], v = data.slice(at + 2, at + 2 + n); at += 2 + n; return v }
  while (at + 2 < data.length) {
    at += 2; field()
    const number = String.fromCharCode(...field()), name = String.fromCharCode(...field()), key = field()
    if (name === 'MIT-MAGIC-COOKIE-1' && (number === '' || number === display)) out.push(key)
  }
  return out
}

export class Display {
  /// null when there is no X11 display on this computer.
  static open() {
    const m = (GLib.getenv('DISPLAY') || '').match(/^(?:unix)?:(\d+)/)
    if (!m) return null
    let keys = []
    try { keys = cookies(GLib.file_get_contents(GLib.getenv('XAUTHORITY') || GLib.get_home_dir() + '/.Xauthority')[1], m[1]) } catch { }
    for (const key of [...keys, null]) try { return new Display(m[1], key) } catch { }
    return null
  }
  constructor(number, key) {
    const client = new Gio.SocketClient({ timeout: 2 }), path = '/tmp/.X11-unix/X' + number
    this.line = client.connect(Gio.UnixSocketAddress.new(path), null)
    this.atoms = new Map(); this.sequence = 0
    const name = key ? bytes('MIT-MAGIC-COOKIE-1') : [], secret = key || []
    this.write([0x6c, 0, ...u16(11), ...u16(0), ...u16(name.length), ...u16(secret.length), 0, 0, ...name, ...Array(pad(name.length)).fill(0), ...secret, ...Array(pad(secret.length)).fill(0)])
    const head = this.read(8), rest = this.read((head[6] | head[7] << 8) * 4)
    if (head[0] !== 1) { this.close(); throw Error('X11 said no') }
    const v = new DataView(rest.buffer, rest.byteOffset), vendor = v.getUint16(16, true)
    this.root = v.getUint32(32 + vendor + pad(vendor) + 8 * rest[21], true)
  }
  close() { try { this.line.close(null) } catch { } }
  write(a) { this.line.get_output_stream().write_all(Uint8Array.from(a), null) }
  read(n) {
    const out = new Uint8Array(n); let got = 0
    while (got < n) { const b = this.line.get_input_stream().read_bytes(n - got, null).toArray(); if (!b.length) throw Error('X11 went away'); out.set(b, got); got += b.length }
    return out
  }
  /// Sends one request and returns its reply, or null if it failed.
  ask(op, detail, body) {
    this.write([op, detail, ...u16(1 + body.length / 4), ...body]); this.sequence = this.sequence + 1 & 0xffff
    for (;;) {
      const head = this.read(32)
      const mine = (head[2] | head[3] << 8) === this.sequence
      if (head[0] === 0) { if (mine) return null; continue }
      if (head[0] !== 1) continue      // an event nobody asked for
      const more = new DataView(head.buffer).getUint32(4, true) * 4, all = new Uint8Array(32 + more)
      all.set(head); if (more) all.set(this.read(more), 32)
      if (mine) return new DataView(all.buffer)
    }
  }
  atom(name) {
    if (!this.atoms.has(name)) { const b = bytes(name), r = this.ask(16, 0, [...u16(b.length), 0, 0, ...b, ...Array(pad(b.length)).fill(0)]); this.atoms.set(name, r ? r.getUint32(8, true) : 0) }
    return this.atoms.get(name)
  }
  /// A window's property as a list of numbers.
  numbers(window, name) {
    const r = this.ask(20, 0, [...u32(window), ...u32(this.atom(name)), ...u32(0), ...u32(0), ...u32(4096)])
    if (!r || r.getUint8(1) !== 32) return []
    return Array.from({ length: r.getUint32(16, true) }, (_, i) => r.getUint32(32 + i * 4, true))
  }
  text(window, name) {
    const r = this.ask(20, 0, [...u32(window), ...u32(this.atom(name)), ...u32(0), ...u32(0), ...u32(256)])
    return r && r.getUint8(1) === 8 ? new TextDecoder().decode(new Uint8Array(r.buffer, 32, r.getUint32(16, true))) : ''
  }
  /// The process behind a window, as the display itself knows it. What a window says about itself can be wrong inside a sandbox.
  pidOf(window) {
    if (this.resource === undefined) {
      const b = bytes('X-Resource'), r = this.ask(98, 0, [...u16(b.length), 0, 0, ...b, ...Array(pad(b.length)).fill(0)])
      this.resource = r && r.getUint8(8) ? r.getUint8(9) : 0
      if (this.resource && !this.ask(this.resource, 0, [1, 2, 0, 0])) this.resource = 0
    }
    if (!this.resource) return this.numbers(window, '_NET_WM_PID')[0] || null
    const r = this.ask(this.resource, 4, [...u32(1), ...u32(window), ...u32(2)])
    return r && r.getUint32(8, true) && r.getUint32(40, true) >= 4 ? r.getUint32(44, true) : null
  }
  /// Ordinary windows a person could see in a task bar, or null when the desktop doesn't say.
  windows() {
    const list = this.numbers(this.root, '_NET_CLIENT_LIST')
    if (!list.length && !this.numbers(this.root, '_NET_SUPPORTING_WM_CHECK').length) return null
    const hidden = this.atom('_NET_WM_STATE_SKIP_TASKBAR'), parts = ['DOCK', 'DESKTOP', 'SPLASH', 'NOTIFICATION'].map(t => this.atom('_NET_WM_WINDOW_TYPE_' + t))
    return list.filter(w => !this.numbers(w, '_NET_WM_STATE').includes(hidden) && !this.numbers(w, '_NET_WM_WINDOW_TYPE').some(t => parts.includes(t)))
      .map(w => ({ window: w, pid: this.pidOf(w), names: this.text(w, 'WM_CLASS').split('\0').filter(Boolean) })).filter(w => w.pid)
  }
  /// The same as pressing its X: the desktop passes the wish on, and the app decides.
  askToClose(window) {
    if (!this.numbers(this.root, '_NET_SUPPORTED').includes(this.atom('_NET_CLOSE_WINDOW'))) return false
    const event = [33, 32, 0, 0, ...u32(window), ...u32(this.atom('_NET_CLOSE_WINDOW')), ...u32(0), ...u32(2), ...u32(0), ...u32(0), ...u32(0)]
    this.write([25, 0, ...u16(11), ...u32(this.root), ...u32(0x180000), ...event]); this.sequence = this.sequence + 1 & 0xffff
    return !!this.ask(43, 0, [])      // a round trip, so it has really been sent
  }
}
