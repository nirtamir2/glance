const screenView = document.querySelector('#screen')
const captions = document.querySelector('.captions')
const buttons = document.querySelectorAll('[data-place]')
const toggle = document.querySelector('#toggle')
const hebrew = document.querySelector('#he')
const english = document.querySelector('#en')
const note = document.querySelector('#demo-note')
const instructions = note.textContent

// Let the longest recorded pair size its own grid rows at every zoom level.
// Replacing a draft never moves a bottom-anchored caption or its translation.
for (const field of [english, hebrew]) {
  const sample = field.cloneNode(true)
  sample.id = field.id + '-size'
  sample.setAttribute('aria-hidden', 'true')
  captions.appendChild(sample)
}

// Keyboard changes are immediate. Only a pointer can opt into movement.
document.addEventListener('pointerdown', () => document.body.classList.add('pointer'), true)
document.addEventListener('keydown', () => document.body.classList.remove('pointer'), true)

for (const button of buttons) button.onclick = event => {
  for (const other of buttons) other.setAttribute('aria-pressed', String(button === other))
  const shouldMove = event.detail > 0 && !matchMedia('(prefers-reduced-motion: reduce)').matches
  screenView.classList.toggle('moving', shouldMove && button.dataset.place !== screenView.dataset.mode)
  screenView.dataset.mode = button.dataset.place
  const floating = button.dataset.place === 'float'
  captions.style.removeProperty('transform')
  if (floating) captions.tabIndex = 0
  else captions.removeAttribute('tabindex')
  note.textContent = floating ? 'Drag the captions or use the arrow keys to move them.' : instructions
  if (floating && !event.detail) captions.focus({preventScroll:true})
}
captions.addEventListener('transitionend', () => screenView.classList.remove('moving'))
toggle.onclick = () => {
  hebrew.hidden = !hebrew.hidden
  toggle.setAttribute('aria-checked', String(!hebrew.hidden))
  document.querySelector('#pair').textContent = hebrew.hidden ? 'EN' : 'EN → HE'
  constrainPosition()
}

// Use the measured caption box so dragging works across screen sizes and RTL.
let drag
function offset() {
  const frame = screenView.getBoundingClientRect()
  const box = captions.getBoundingClientRect()
  return [box.left - frame.left - screenView.clientLeft, box.top - frame.top - screenView.clientTop]
}
function move(x, y) {
  screenView.classList.remove('moving')
  x = Math.max(0, Math.min(x, screenView.clientWidth - captions.offsetWidth))
  y = Math.max(31, Math.min(y, screenView.clientHeight - captions.offsetHeight))
  captions.style.transform = 'translate(' + x + 'px,' + y + 'px)'
}
function constrainPosition() {
  if (captions.style.transform) move(...offset())
}
new ResizeObserver(constrainPosition).observe(screenView)
captions.onpointerdown = event => {
  if (!event.isPrimary || screenView.dataset.mode !== 'float' || event.button !== 0) return
  captions.focus({preventScroll:true})
  const [x, y] = offset()
  drag = [event.clientX - x, event.clientY - y]
  captions.setPointerCapture(event.pointerId)
  move(x, y)
}
captions.onpointermove = event => {
  if (drag && captions.hasPointerCapture(event.pointerId)) move(event.clientX - drag[0], event.clientY - drag[1])
}
captions.onlostpointercapture = () => { drag = null }
captions.onkeydown = event => {
  if (event.key === 'Escape') {
    document.querySelector('[data-place=float]').focus({preventScroll:true})
    return
  }
  const direction = {ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1]}[event.key]
  if (!direction || screenView.dataset.mode !== 'float') return
  event.preventDefault()
  const [x, y] = offset()
  move(x + direction[0] * 10, y + direction[1] * 10)
}

// An edited replay of Glance's local recognition trace, synced to the media
// clock. Skip unstable hypotheses and keep the actual three final captions.
const cues = [
  [0, 'Listening…'],
  [0.68, 'Could we move'],
  [1.32, 'Could we move the meeting to'],
  [2.56, 'Could we move the meeting to Thursday?'],
  [3.48, 'Could we move the meeting to Thursday?', 'נוכל להעביר את הפגישה ליום חמישי?'],
  [4.48, 'I have another'],
  [4.8, 'I have another call.'],
  [5.48, 'I have another call.', 'יש לי שיחה נוספת.'],
  [6.2, 'On Wednesday'],
  [6.52, 'On Wednesday morning.'],
  [7.48, 'On Wednesday morning.', 'ביום רביעי בבוקר.']
]
const demo = document.querySelector('#demo')
const players = document.querySelectorAll('[data-play]')
const elapsed = document.querySelector('#elapsed')
const error = document.querySelector('#demo-error')
const seek = document.querySelector('#seek')
const statusLabel = document.querySelector('#status')
// Peak levels of demo.mp3 in 150ms slices. The range provides native
// keyboard and touch seeking, and only the played portion is recolored.
const levels = [9, 17, 18, 17, 26, 26, 18, 13, 15, 14, 3, 3, 3, 3, 3, 15, 21, 12, 18, 11, 3, 3, 3, 3, 3, 3, 32, 27, 16, 19, 15, 21, 15, 3, 3, 3, 3, 3, 3, 19, 18, 16, 16, 16, 17, 13, 4, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3]
const wave = document.querySelector('#wave')
const bars = levels.map((height, i) => {
  const bar = document.createElementNS('http://www.w3.org/2000/svg', 'rect')
  bar.setAttribute('x', i*4+1)
  bar.setAttribute('y', (36-height)/2)
  bar.setAttribute('height', height)
  bar.setAttribute('width', 2.5)
  bar.setAttribute('rx', 1.25)
  bar.setAttribute('fill', 'currentColor')
  wave.appendChild(bar)
  return bar
})
let activeCue, frame, played = 0
seek.oninput = () => {
  demo.currentTime = seek.valueAsNumber
  sync()
  if (demo.paused) updatePlayer()
}

function sync() {
  const cue = cues.findLast(c => c[0] <= demo.currentTime)
  if (cue !== activeCue) {
    activeCue = cue
    english.textContent = cue[1]
    hebrew.textContent = cue[2] || ''
    constrainPosition()
  }
  const progress = Math.min(9, Math.round(demo.currentTime * 10) / 10)
  if (seek.valueAsNumber !== progress) seek.valueAsNumber = progress
  const nextBar = Math.round(progress / 9 * bars.length)
  while (played < nextBar) bars[played++].setAttribute('fill', 'var(--lilac)')
  while (played > nextBar) bars[--played].setAttribute('fill', 'currentColor')
  const time = '0:0' + (demo.ended ? 9 : Math.min(9, Math.floor(demo.currentTime))) + ' / 0:09'
  if (elapsed.textContent !== time) {
    elapsed.textContent = time
    seek.setAttribute('aria-valuetext', Math.floor(demo.currentTime) + ' of 9 seconds')
  }
}
function tick() {
  sync()
  if (!demo.paused) frame = requestAnimationFrame(tick)
}
function updatePlayer() {
  cancelAnimationFrame(frame)
  const playing = !demo.paused
  const finished = demo.ended || demo.currentTime >= seek.max
  statusLabel.textContent = playing ? 'Playing' : finished ? 'Finished' : demo.currentTime ? 'Paused' : 'Preview'
  for (const button of players) {
    button.querySelector('path').setAttribute('d', playing ? 'M3 2h4v12H3zM9 2h4v12H9z' : 'M4 2L14 8 4 14Z')
    button.querySelector('span').textContent = playing ? 'Pause demo' : finished ? 'Replay demo' : demo.currentTime ? 'Resume demo' : 'Play demo'
  }
  if (playing) tick()
  else if (demo.currentTime) sync()
}
for (const event of ['playing', 'pause', 'ended']) demo.addEventListener(event, updatePlayer)
demo.addEventListener('seeked', () => {
  sync()
  if (demo.paused) updatePlayer()
})
for (const button of players) button.onclick = async () => {
  if (button.classList.contains('try')) {
    document.querySelector('#preview').scrollIntoView({block: 'center'})
    document.querySelector('.play').focus({preventScroll:true})
  }
  if (!demo.paused) return demo.pause()
  if (demo.ended || demo.currentTime >= seek.max) demo.currentTime = 0
  error.hidden = true
  try {
    await demo.play()
  } catch (failure) {
    if (failure.name !== 'AbortError') error.hidden = false
    updatePlayer()
  }
}
