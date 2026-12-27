const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const test = require('node:test')
const vm = require('node:vm')

const app = fs.readFileSync(path.join(__dirname, '../../priv/static/app.js'), 'utf8')
const voice = app.slice(app.indexOf('const Voice = {'), app.indexOf('// Cards to vote:'))

function button() {
  return {dataset: {}, setAttribute() {}, classList: {toggle() {}}, querySelector() {}}
}

function setup(supported = true) {
  let recognition
  class Recognition {
    constructor() { recognition = this }
    start() { this.started = true }
    stop() { this.stopped = true }
    abort() { this.aborted = true }
  }
  const mic = button()
  const status = {textContent: ''}
  const field = {
    id: 'testo-0', value: 'Ho mangiato', maxLength: 100, changes: 0,
    dispatchEvent(event) {
      assert.equal(event.type, 'input')
      assert.equal(event.bubbles, true)
      this.changes++
    }
  }
  const elements = {'[data-dictate]': mic, '#dictation-status': status, '#frase textarea': field}
  const el = {dataset: {busy: 'no'}, querySelector: selector => elements[selector], addEventListener() {}}
  const document = {addEventListener() {}, removeEventListener() {}, querySelector() {}}
  const Voice = vm.runInNewContext(`${voice}\nVoice`, {
    window: {webkitSpeechRecognition: supported ? Recognition : undefined},
    navigator: {}, document, Event, clearTimeout
  })
  const hook = {...Voice, el, upload() { assert.fail('La dettatura non carica audio') }}
  hook.mounted()
  return {hook, mic, status, field, recognition: () => recognition}
}

function result(transcript) {
  return Object.assign([{transcript}], {isFinal: true})
}

test('dettatura italiana senza OpenAI aggiunge il testo e aggiorna l’anteprima', () => {
  const {hook, mic, field, recognition} = setup()
  assert.equal(mic.disabled, false)
  hook.dictate()
  const speech = recognition()
  assert.equal(speech.lang, 'it-IT')
  assert.equal(speech.started, true)
  speech.onresult({results: [result('delle mele')]})
  speech.onresult({results: [result('delle mele'), result('e pane')]})
  assert.equal(field.value, 'Ho mangiato delle mele e pane')
  assert.equal(field.changes, 2)
  hook.dictate()
  assert.equal(speech.stopped, true)
  speech.onend()
  assert.equal(hook.recognition, null)
})

test('browser senza riconoscimento: testo manuale disponibile', () => {
  const {hook, mic, status, field} = setup(false)
  assert.equal(mic.disabled, true)
  assert.match(status.textContent, /tastiera/)
  hook.dictate()
  assert.equal(field.value, 'Ho mangiato')
})

test('errore e disconnessione interrompono il riconoscimento e ignorano risultati tardivi', () => {
  const {hook, field, status, recognition} = setup()
  hook.dictate()
  const first = recognition()
  first.onerror()
  assert.equal(first.aborted, true)
  assert.match(status.textContent, /permessi/)
  hook.dictate()
  const second = recognition()
  hook.disconnected()
  assert.equal(second.aborted, true)
  first.onresult({results: [result('testo tardivo')]})
  second.onresult({results: [result('testo tardivo')]})
  assert.equal(field.value, 'Ho mangiato')
})
