// What the files of the window share: short helpers, how the page was opened, and what is going on right now.
'use strict'

const $ = (selector, inside = document) => inside.querySelector(selector)

// The program around the page, on Windows and Linux. Missing when the page is opened in a browser.
// The page can only ask it for a few named things: hello, scene, check, open, close, force and save.
const native = window.chrome && window.chrome.webview
const send = message => native && native.postMessage(message)

// index.html?example=memory shows made-up readings, and so does a plain browser.
const options = new URLSearchParams(location.search)
const wantedExample = options.get('example')
const exampleName = Rules.EXAMPLES.includes(wantedExample) ? wantedExample : native ? null : 'memory'
const measuring = options.get('measure')      // only for measuring how much work the page itself is

const calmWish = matchMedia('(prefers-reduced-motion: reduce)')
const words = $('#words')
const stage = $('#stage')
const { body } = document

const state = {
  phase: 'ready',        // ready, checking or done
  answer: null,          // the diagnosis on screen
  machine: '',           // such as "Intel Core i5, 8 GB memory"
  reason: '',            // why it is checking again, or empty
  note: '',              // the small line under the main button
  stuck: null,           // the id of an app that was asked to close and is still open, or null
  isFront: !native,      // the window is the one in use
  isDragging: false,     // a thing is off the pile, so the bunny's canvas covers the whole window
}
const loads = new Map()      // id -> what the diagnosis says about that thing on the bunny's head

// Many short pencil strokes are far slower on the graphics chip than on the processor.
// This asks for the processor.
const penFor = canvas => canvas.getContext('2d', { willReadFrequently: true })

// Pixels for every unit on this screen. More than 2 costs a lot and can't be seen.
const sharpness = () => Math.min(devicePixelRatio, 2)
