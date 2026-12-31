const screenView = document.querySelector('#screen')
const buttons = document.querySelectorAll('[data-place]')
for (const b of buttons) b.onclick = () => {
  for (const other of buttons) other.setAttribute('aria-pressed', String(b === other))
  screenView.dataset.mode = b.dataset.place
}
const toggle = document.querySelector('#toggle')
const hebrew = document.querySelector('#he')
const english = document.querySelector('#en')
toggle.onclick = () => {
  hebrew.hidden = !hebrew.hidden
  toggle.setAttribute('aria-checked', String(!hebrew.hidden))
}
const phrases = [
  [english.textContent, hebrew.textContent],
  ['I said 15%, not 50%.', 'אמרתי 15%, לא 50%.'],
  ['Can you share your screen?', 'אפשר לשתף את המסך?'],
  ['Let’s take a short break.', 'בואו נצא להפסקה קצרה.']
]
let phrase = 0
document.querySelector('#next').onclick = () => {
  phrase = (phrase + 1) % phrases.length
  english.textContent = phrases[phrase][0]
  hebrew.textContent = phrases[phrase][1]
}
