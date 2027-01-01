// The words that differ between Windows and Linux. rules.js uses them.
// The window says which system it is on by setting LapDocOS before this file loads.
(function (root) {
'use strict'

const WINDOWS = {
  // memory
  traffic: 'memory and the disk, which is much slower',
  noTraffic: "It isn't using the disk to make up for it yet, so I'm less certain.",
  promised: (used, limit) => `Windows has promised ${used} to what's open, out of the ${limit} it can give.`,
  moving: 'Moving between memory and disk',

  // the list of running programs
  listTitle: 'Look at it in Task Manager',
  list: 'Opens Task Manager, which lists everything that is running. Nothing is closed for you.',
  listOne: name => `${name} has no window, so I can't ask it to close. ` +
    'This opens Task Manager, where it is listed. Nothing is closed for you.',

  // work the system does by itself
  indexing: 'Windows is sorting your files for search',
  scanning: 'Windows is checking your files for viruses',
  updating: ['Windows is updating itself', 'It stops by itself when it is done. It may ask you to restart.'],
  systemBusy: 'Windows is busy with its own work',
  systemPart: name => `A part of Windows called ${name}`,
  ownWork: "Windows' own work",

  // the disk
  diskTrouble: 'Windows uses that space when memory runs short, so the two can add up.',
  disk: 'Windows needs free space to work, and updates may fail.',
  storageTitle: 'Open Storage settings',
  storage: 'Opens Settings at Storage, which shows what takes up space. You decide what to remove.',

  // power
  saver: 'Battery saver is on',
  saverWhy: 'Windows holds apps back in this mode to save battery.',
  saverTitle: 'Open Battery settings',
  saverFix: 'Opens Settings at Power and battery. You can turn Battery saver off there. ' +
    'The battery will run down faster.',
  noHeat: "I can't check for heat on Windows.",

  // restarting and starting up
  restart: [
    "Shutting down often doesn't count, because Windows saves its state to start faster. Restarting does.",
  ],
  restartFix: 'Save your work, then choose Restart from the Start menu.',
  startup: count => `I found ${count} apps set to start with Windows.`,
  startupFix: 'Opens Settings at Startup apps. You choose what stays on. Nothing is changed for you.',

  // after asking an app to close
  background: 'You may find it near the clock.',
  refused: name => `Windows didn't let me ask ${name}. Try closing it yourself.`,

  example: { browser: 'Edge', music: 'Media Player', notes: 'Notepad' },
}

const LINUX = {
  // memory
  traffic: 'memory and swap space, which is slower',
  noTraffic: "It isn't leaning on swap space yet, so I'm less certain.",
  promised: (used, limit) => `${used} has been promised to what's open, out of ${limit}.`,
  moving: 'Moving between memory and swap',

  // the list of running programs
  listTitle: 'Look at it in the system monitor',
  list: 'Opens your system monitor, which lists everything that is running. Nothing is closed for you.',
  listOne: name => `I can't ask ${name} to close. ` +
    'This opens your system monitor, where it is listed. Nothing is closed for you.',

  // work the system does by itself
  indexing: 'Your files are being sorted for search',
  scanning: 'Your files are being checked for viruses',
  updating: ['Updates are being installed', 'It stops by itself when it is done.'],
  systemBusy: 'A background service is busy',
  systemPart: name => `A service called ${name}`,
  ownWork: 'Updates and file indexing',

  // the disk
  diskTrouble: 'A full disk makes everything harder when memory is short too.',
  disk: 'The system needs free space to work, and updates may fail.',
  storageTitle: 'See what takes up space',
  storage: 'Opens your disk usage app, which shows what takes up space. You decide what to remove.',

  // power
  saver: 'Power saver is on',
  saverWhy: 'The processor is held back in this mode to save battery.',
  saverTitle: 'Open Power settings',
  saverFix: 'Opens Settings at Power. You can choose another power mode there. ' +
    'The battery will run down faster.',
  noHeat: "I couldn't check for heat on this PC.",

  // restarting and starting up
  restart: [],
  restartFix: 'Save your work, then restart it.',
  startup: count => `I found ${count} apps set to start when you sign in.`,
  startupFix: 'Opens your startup apps. You choose what stays on. Nothing is changed for you.',

  // after asking an app to close
  background: '',
  refused: name => `${name} couldn't be asked. Try closing it yourself.`,

  example: { browser: 'Firefox', music: 'Rhythmbox', notes: 'Text Editor' },
}

root.Words = root.LapDocOS === 'linux' ? LINUX : WINDOWS
})(typeof window === 'undefined' ? globalThis : window)
