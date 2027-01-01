// Made-up readings for pictures, tests and design work. Always labelled in the window.
(function (root) {
'use strict'

const { GiB, MiB, words } = root.Rules
const EXAMPLES = ['healthy', 'memory', 'disk', 'busy', 'unsure', 'several']

const app = (id, name, memoryGiB, more = {}) => ({
  id: 'example.' + id, name, kind: 'app',
  coresUsed: 0, memoryBytes: memoryGiB * GiB, pageProcesses: 0,
  ...more,
})
const browser = (memoryGiB, coresUsed, pageProcesses) =>
  app('browser', words.example.browser, memoryGiB, { kind: 'browser', coresUsed, pageProcesses })
const music = memoryGiB => app('music', words.example.music, memoryGiB)
const notes = memoryGiB => app('notes', words.example.notes, memoryGiB)
const photos = memoryGiB => app('photos', 'Photos', memoryGiB)

// All in GiB, except the traffic between memory and disk, which is in MiB a second.
const memoryWith = (available, committed, commitLimit, traffic) => ({
  totalBytes: 8 * GiB,
  availableBytes: available * GiB,
  commitBytes: committed * GiB,
  commitLimitBytes: commitLimit * GiB,
  trafficBytesPerSecond: traffic * MiB,
  low: false,
})

const healthy = () => ({
  memory: memoryWith(3.6, 6, 12, 0.2),
  cpu: { cores: 8, busy: 0.14 },
  apps: [browser(1.1, 0.2, 9), music(0.5), notes(0.3)],
  disk: { totalBytes: 237 * GiB, freeBytes: 96 * GiB },
  batterySaver: false,
  uptimeDays: 4,
  startupApps: 5,
  machine: { chip: 'Intel Core i5' },
  seconds: 6,
})

// The readings called `name`, after closing the apps whose ids are in `closed`.
function example(name, closed = []) {
  const m = healthy()
  const browserClosed = closed.includes('example.browser')
  const memoryAfterClosing = memoryWith(3.4, 7, 16, 0.2)

  if (name === 'memory') {
    m.memory = browserClosed ? memoryAfterClosing : memoryWith(0.3, 13, 16, 64)
    m.apps = [browser(3.2, 0.6, 46), photos(1.2), music(0.7), notes(0.5)]
    m.disk.freeBytes = (browserClosed ? 25 : 11) * GiB
    m.uptimeDays = 23
  }
  if (name === 'disk') m.disk.freeBytes = 3.1 * GiB
  if (name === 'busy') {
    m.cpu.busy = closed.length ? 0.12 : 0.82
    m.apps = [app('export', 'Video Export', 1, { coresUsed: 5.1 })]
  }
  if (name === 'unsure') m.memory = null
  if (name === 'several') {      // three of the problems come from the same app
    m.memory = browserClosed ? memoryAfterClosing : memoryWith(0.35, 12, 16, 48)
    m.cpu.busy = browserClosed ? 0.12 : 0.71
    m.apps = [browser(3.4, 2.6, 52), photos(1.1), music(0.6), notes(0.4)]
    m.disk.freeBytes = 11 * GiB
    m.batterySaver = true
    m.uptimeDays = 23
    m.startupApps = 14
  }
  m.apps = m.apps.filter(a => !closed.includes(a.id))
  return m
}

Object.assign(root.Rules, { example, EXAMPLES })
})(typeof window === 'undefined' ? globalThis : window)
