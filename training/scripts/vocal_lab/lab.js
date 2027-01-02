const byId = id => document.getElementById(id)
const song = byId('song')
const phrase = byId('phrase')
const speed = byId('speed')
const source = byId('source')
const reference = byId('reference')
const take = byId('take')
const record = byId('record')
const upload = byId('upload')
const file = byId('file')
const result = byId('result')
const message = byId('status')
const timer = byId('timer')
let phrases = []
let recorder
let clock
let stopPlayback
let selected
let sampleURL

function pauseAudio() {
  clearTimeout(stopPlayback)
  reference.pause()
  take.pause()
}

function setBusy(busy) {
  for (const control of [song, phrase, source, speed, record, upload]) control.disabled = busy
  reference.controls = !busy
  take.controls = !busy
}

function reset() {
  pauseAudio()
  message.textContent = ''
  timer.textContent = ''
  result.hidden = true
  take.hidden = true
  take.removeAttribute('src')
  if (sampleURL) URL.revokeObjectURL(sampleURL)
  sampleURL = null
}

function loadSample() {
  pauseAudio()
  reference.src = '/audio/' + phrase.value + '?vocal=' + source.value
  reference.defaultPlaybackRate = Number(speed.value)
  reference.playbackRate = Number(speed.value)
}

function showPhrase() {
  reset()
  const current = phrases.find(item => item.key === phrase.value)
  byId('lyrics').textContent = current.text
  byId('referenceTime').textContent = 'Câu ' + current.number + ' · ' + (current.duration / Number(speed.value)).toFixed(1) + ' giây'
  loadSample()
}

function chooseSong() {
  const list = phrases.filter(item => item.title === song.value)
  phrase.replaceChildren(...list.map(item => new Option('Câu ' + item.number, item.key)))
  showPhrase()
}

song.onchange = chooseSong
phrase.onchange = showPhrase
speed.onchange = showPhrase
source.onchange = loadSample
reference.onplay = () => take.pause()
take.onplay = () => reference.pause()

function playSection(audio, center) {
  pauseAudio()
  audio.currentTime = Math.max(0, center - 1.1)
  audio.play().then(() => {
    const duration = (center + 1.2 - audio.currentTime) / audio.playbackRate
    stopPlayback = setTimeout(() => audio.pause(), duration * 1000)
  }).catch(() => { message.textContent = 'Hãy bấm lại khi âm thanh đã tải xong.' })
}

byId('playRef').onclick = () => playSection(reference, selected.ref)
byId('playTake').onclick = () => playSection(take, selected.take)

function showGrade(data) {
  const reasons = {
    weak: 'Chưa nghe rõ giọng. Hãy đưa mic gần hơn và hát trọn câu.',
    clipping: 'Âm thanh bị vỡ. Hãy lùi xa mic và thu lại.',
    bleed: 'Bản mẫu lọt vào mic. Hãy thử dùng tai nghe rồi hát lại.',
    incomplete: 'Độ dài giọng hát khác nhiều so với mẫu. Kiểm tra câu và tốc độ đã chọn.',
    flat: 'Đường cao độ gần như phẳng. Hãy thử thu lại rõ giai điệu.',
    anchors: 'Chưa ghép được đủ nốt trụ. Hãy thử lại hoặc chọn câu khác.',
    reversed: 'Thứ tự giai điệu khác nhiều so với mẫu. Hãy kiểm tra lại câu đã chọn.',
    reference: 'Mẫu này thiếu dữ liệu cao độ. Hãy chọn câu khác.'
  }
  if (data.score === null) {
    message.textContent = reasons[data.status] || 'Chưa đủ dữ liệu. Hãy thu lại.'
    return
  }
  message.textContent = ''
  byId('score').textContent = data.score.toFixed(1) + ' / 100'
  const shift = data.shift / 100
  byId('shift').textContent = 'Đã bù tông ' + (shift > 0 ? '+' : '') + shift.toFixed(1) + ' bán âm'
  byId('review').textContent = data.review || ''
  result.hidden = false
  const markers = byId('markers')
  markers.replaceChildren()
  let worst
  let largest = -1
  for (const anchor of data.anchors) {
    const button = document.createElement('button')
    button.className = anchor.verdict
    button.textContent = anchor.ref.toFixed(1) + 's ' + (anchor.verdict === 'ok' ? '✓' : anchor.error > 0 ? '↑' : '↓')
    button.onclick = () => {
      selected = anchor
      for (const mark of markers.children) mark.setAttribute('aria-pressed', mark === button)
      const near = anchor.verdict === 'ok'
      const direction = anchor.error > 0 ? 'cao hơn' : 'thấp hơn'
      const assessment = near ? 'gần đúng cao độ' : direction + ' khoảng ' + Math.abs(anchor.error) + ' cent'
      byId('detail').textContent = 'Mẫu ' + anchor.ref.toFixed(2) + 's · Bạn ' + anchor.take.toFixed(2) + 's · ' + assessment
    }
    if (Math.abs(anchor.error) > largest) {
      largest = Math.abs(anchor.error)
      worst = button
    }
    markers.append(button)
  }
  worst.click()
  result.scrollIntoView({behavior:'smooth',block:'nearest'})
}

async function analyze(blob) {
  setBusy(true)
  message.textContent = 'Đang đo cao độ và so giai điệu…'
  try {
    if (blob.size > 25 * 1024 * 1024) throw Error('Tệp vượt 25 MB.')
    const context = new OfflineAudioContext(1, 1, 16000)
    const decoded = await context.decodeAudioData(await blob.arrayBuffer())
    if (decoded.duration > 60.5) throw Error('Hãy chọn đoạn dài tối đa 60 giây.')
    const pcm = new Int16Array(Math.min(decoded.length, 960000))
    const channels = Array.from({length:decoded.numberOfChannels}, (_,i) => decoded.getChannelData(i))
    for (let i = 0; i < pcm.length; i++) {
      let sum = 0
      for (const channel of channels) sum += channel[i]
      pcm[i] = Math.round(32767 * Math.min(1, Math.max(-1, sum / channels.length)))
    }
    sampleURL = URL.createObjectURL(blob)
    take.src = sampleURL
    take.hidden = false
    const response = await fetch('/grade/' + phrase.value + '?speed=' + speed.value, {
      method:'POST', headers:{'Content-Type':'application/octet-stream'}, body:pcm
    })
    if (!response.ok) throw Error(response.status === 429 ? 'Máy đang chấm lượt khác, hãy thử lại.' : 'Chưa chấm được. Hãy thử lại.')
    showGrade(await response.json())
  } catch(error) {
    message.textContent = error.name === 'EncodingError' ? 'Không đọc được tệp. Hãy thử WAV hoặc MP3.' : error.message
  } finally {
    setBusy(false)
  }
}

upload.onclick = () => file.click()
file.onchange = () => {
  const blob = file.files[0]
  file.value = ''
  if (!blob) return
  reset()
  analyze(blob)
}

record.onclick = async () => {
  if (recorder?.state === 'recording') {
    recorder.stop()
    return
  }
  if (!navigator.mediaDevices?.getUserMedia || !window.MediaRecorder) {
    message.textContent = 'Trình duyệt chưa hỗ trợ thu mic. Hãy mở bằng Chrome hoặc chọn tệp.'
    return
  }
  pauseAudio()
  setBusy(true)
  let stream
  try {
    stream = await navigator.mediaDevices.getUserMedia({audio:{echoCancellation:true,autoGainControl:false}})
    const chunks = []
    recorder = new MediaRecorder(stream)
    recorder.ondataavailable = event => {if (event.data.size) chunks.push(event.data)}
    recorder.onstop = () => {
      clearInterval(clock)
      stream.getTracks().forEach(track => track.stop())
      record.textContent = '● Thu giọng'
      record.classList.remove('active')
      analyze(new Blob(chunks, {type: recorder.mimeType}))
    }
    reset()
    recorder.start()
    record.disabled = false
    record.classList.add('active')
    record.textContent = '■ Dừng và chấm'
    const start = performance.now()
    clock = setInterval(() => {
      const elapsed = (performance.now() - start) / 1000
      timer.textContent = Math.floor(elapsed) + ' / 60 giây'
      if (elapsed >= 59.8 && recorder.state === 'recording') recorder.stop()
    }, 200)
  } catch {
    stream?.getTracks().forEach(track => track.stop())
    message.textContent = 'Không mở được mic. Hãy kiểm tra quyền micro hoặc chọn tệp thu sẵn.'
    setBusy(false)
  }
}

window.onpagehide = () => recorder?.stream.getTracks().forEach(track => track.stop())

async function start() {
  const response = await fetch('/phrases')
  phrases = await response.json()
  const titles = new Set(phrases.map(item => item.title))
  song.replaceChildren(...Array.from(titles, name => new Option(name, name)))
  song.value = phrases.find(item => item.key === 'L04_00').title
  chooseSong()
  setBusy(false)
}
start().catch(() => {message.textContent = 'Không tải được danh sách câu mẫu.'})
