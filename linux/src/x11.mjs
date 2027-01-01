// The few words of the X11 protocol LapDoc needs: which windows are open, whose they are, and "please close".
// Speaking them directly keeps extra tools off the list of things to install.
// Under Wayland this sees only the apps that still use X11.
//
// X11 is a conversation over a socket. Every request starts with a number that says what is asked,
// and all numbers are sent lowest byte first. The rules:
// https://www.x.org/releases/current/doc/xproto/x11protocol.html
import Gio from 'gi://Gio'
import GLib from 'gi://GLib'

// The requests used here.
const INTERN_ATOM = 16
const GET_PROPERTY = 20
const SEND_EVENT = 25
const GET_INPUT_FOCUS = 43
const QUERY_EXTENSION = 98

const CLIENT_MESSAGE = 33                      // the kind of event a window manager listens to
const TO_WINDOW_MANAGER = 0x180000             // who should get it
const FROM_A_PERSON = 2                        // "this was asked for by a person using the desktop"

// ---- numbers and text as bytes

const bytesOf = text => new TextEncoder().encode(text)
const u16 = n => [n & 255, (n >> 8) & 255]
const u32 = n => [n & 255, (n >>> 8) & 255, (n >>> 16) & 255, (n >>> 24) & 255]
// Everything is filled up with zeros to a multiple of four bytes.
const padding = length => (4 - (length % 4)) % 4
const padded = bytes => [...bytes, ...Array(padding(bytes.length)).fill(0)]

/// Keys for this display from an Xauthority file.
export function cookies(data, display) {
  const keys = []
  let at = 0
  const field = () => {                        // two bytes of length, then the value
    const length = (data[at] << 8) | data[at + 1]
    const value = data.slice(at + 2, at + 2 + length)
    at += 2 + length
    return value
  }
  while (at + 2 < data.length) {
    at += 2                                    // the kind of address
    field()                                    // the address
    const number = String.fromCharCode(...field())
    const name = String.fromCharCode(...field())
    const key = field()
    if (name === 'MIT-MAGIC-COOKIE-1' && (number === '' || number === display)) keys.push(key)
  }
  return keys
}

export class Display {
  /// null when there is no X11 display on this computer.
  static open() {
    const match = (GLib.getenv('DISPLAY') || '').match(/^(?:unix)?:(\d+)/)
    if (!match) return null
    const [, number] = match
    let keys = []
    try {
      const file = GLib.getenv('XAUTHORITY') || GLib.get_home_dir() + '/.Xauthority'
      keys = cookies(GLib.file_get_contents(file)[1], number)
    } catch {}
    for (const key of [...keys, null]) {       // null: some displays need no key
      try {
        return new Display(number, key)
      } catch {}
    }
    return null
  }

  constructor(number, key) {
    const client = new Gio.SocketClient({ timeout: 2 })
    this.line = client.connect(Gio.UnixSocketAddress.new('/tmp/.X11-unix/X' + number), null)
    this.atoms = new Map()
    this.sequence = 0                          // how many requests were sent, which replies repeat
    this.greet(key)
  }

  /// Says hello with the key, and learns the number of the root window.
  greet(key) {
    const name = key ? bytesOf('MIT-MAGIC-COOKIE-1') : []
    const secret = key || []
    this.write([
      0x6c, 0,                                 // "l": lowest byte first
      ...u16(11), ...u16(0),                   // version 11.0
      ...u16(name.length), ...u16(secret.length),
      0, 0,
      ...padded(name), ...padded(secret),
    ])
    const head = this.read(8)
    const rest = this.read((head[6] | (head[7] << 8)) * 4)
    if (head[0] !== 1) {
      this.close()
      throw Error('X11 said no')
    }
    const view = new DataView(rest.buffer, rest.byteOffset)
    const vendorLength = view.getUint16(16, true)
    const formats = rest[21]
    // After 32 fixed bytes come the vendor's name and a list of formats. Then the first screen begins.
    this.root = view.getUint32(32 + vendorLength + padding(vendorLength) + 8 * formats, true)
  }

  close() {
    try {
      this.line.close(null)
    } catch {}
  }

  write(bytes) {
    this.line.get_output_stream().write_all(Uint8Array.from(bytes), null)
  }

  read(length) {
    const all = new Uint8Array(length)
    let count = 0
    while (count < length) {
      const part = this.line.get_input_stream().read_bytes(length - count, null).toArray()
      if (!part.length) throw Error('X11 went away')
      all.set(part, count)
      count += part.length
    }
    return all
  }

  send(request, detail, body) {
    this.write([request, detail, ...u16(1 + body.length / 4), ...body])
    this.sequence = (this.sequence + 1) & 0xffff
  }

  /// Sends one request and returns its reply, or null if it failed.
  ask(request, detail, body) {
    this.send(request, detail, body)
    for (;;) {
      const head = this.read(32)
      const isMine = (head[2] | (head[3] << 8)) === this.sequence
      const isError = head[0] === 0
      const isReply = head[0] === 1
      if (isError && isMine) return null
      if (!isReply) continue                   // an event nobody asked for, or an old error
      const more = new DataView(head.buffer).getUint32(4, true) * 4
      const all = new Uint8Array(32 + more)
      all.set(head)
      if (more) all.set(this.read(more), 32)
      if (isMine) return new DataView(all.buffer)
    }
  }

  // Requests that carry a name have its length first.
  askByName(request, name) {
    const bytes = bytesOf(name)
    return this.ask(request, 0, [...u16(bytes.length), 0, 0, ...padded(bytes)])
  }

  /// X11 has a number for every name, called an atom.
  atom(name) {
    if (!this.atoms.has(name)) {
      const reply = this.askByName(INTERN_ATOM, name)
      this.atoms.set(name, reply ? reply.getUint32(8, true) : 0)
    }
    return this.atoms.get(name)
  }

  property(window, name, mostWords) {
    const anyType = 0
    const start = 0
    return this.ask(GET_PROPERTY, 0, [
      ...u32(window), ...u32(this.atom(name)), ...u32(anyType), ...u32(start), ...u32(mostWords),
    ])
  }
  /// A window's property as a list of numbers.
  numbers(window, name) {
    const reply = this.property(window, name, 4096)
    if (!reply || reply.getUint8(1) !== 32) return []
    const count = reply.getUint32(16, true)
    return Array.from({ length: count }, (_, i) => reply.getUint32(32 + i * 4, true))
  }
  text(window, name) {
    const reply = this.property(window, name, 256)
    if (!reply || reply.getUint8(1) !== 8) return ''
    return new TextDecoder().decode(new Uint8Array(reply.buffer, 32, reply.getUint32(16, true)))
  }

  /// The process behind a window, as the display itself knows it.
  /// What a window says about itself can be wrong inside a sandbox.
  pidOf(window) {
    if (this.resource === undefined) this.resource = this.findResourceExtension()
    if (!this.resource) return this.numbers(window, '_NET_WM_PID')[0] || null
    const queryIds = 4
    const onePid = [...u32(1), ...u32(window), ...u32(2)]
    const reply = this.ask(this.resource, queryIds, onePid)
    const hasPid = reply && reply.getUint32(8, true) && reply.getUint32(40, true) >= 4
    return hasPid ? reply.getUint32(44, true) : null
  }
  /// The number of the X-Resource extension, or 0 when this display doesn't have it.
  findResourceExtension() {
    const reply = this.askByName(QUERY_EXTENSION, 'X-Resource')
    const number = reply && reply.getUint8(8) ? reply.getUint8(9) : 0
    const queryVersion = 0
    return number && this.ask(number, queryVersion, [1, 2, 0, 0]) ? number : 0
  }

  /// Ordinary windows a person could see in a task bar, or null when the desktop doesn't say.
  windows() {
    const list = this.numbers(this.root, '_NET_CLIENT_LIST')
    if (!list.length && !this.numbers(this.root, '_NET_SUPPORTING_WM_CHECK').length) return null
    const hidden = this.atom('_NET_WM_STATE_SKIP_TASKBAR')
    const partsOfDesktop = ['DOCK', 'DESKTOP', 'SPLASH', 'NOTIFICATION']
      .map(type => this.atom('_NET_WM_WINDOW_TYPE_' + type))
    const isOrdinary = window =>
      !this.numbers(window, '_NET_WM_STATE').includes(hidden) &&
      !this.numbers(window, '_NET_WM_WINDOW_TYPE').some(type => partsOfDesktop.includes(type))
    return list
      .filter(isOrdinary)
      .map(window => ({
        window,
        pid: this.pidOf(window),
        names: this.text(window, 'WM_CLASS').split('\0').filter(Boolean),
      }))
      .filter(found => found.pid)
  }

  /// The same as pressing its X: the desktop passes the wish on, and the app decides.
  askToClose(window) {
    const supported = this.numbers(this.root, '_NET_SUPPORTED')
    const closeWindow = this.atom('_NET_CLOSE_WINDOW')
    if (!supported.includes(closeWindow)) return false
    const event = [
      CLIENT_MESSAGE, 32, 0, 0,
      ...u32(window), ...u32(closeWindow),
      ...u32(0), ...u32(FROM_A_PERSON), ...u32(0), ...u32(0), ...u32(0),
    ]
    this.send(SEND_EVENT, 0, [...u32(this.root), ...u32(TO_WINDOW_MANAGER), ...event])
    return !!this.ask(GET_INPUT_FOCUS, 0, [])      // a round trip, so it has really been sent
  }
}
