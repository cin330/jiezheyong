import './icons.js'
const $ = (id) => document.getElementById(id)
let session = '',
  picture = false,
  previewURL
const keys = {}
function requestId(mode) {
  return (keys[mode] ??= [...crypto.getRandomValues(new Uint8Array(16))]
    .map((b) => b.toString(16).padStart(2, '0'))
    .join(''))
}
function notify(message, ok = false) {
  $('message').textContent = message
  $('message').hidden = !message
  $('message').classList.toggle('ok', ok)
}
async function post(path, body, headers = {}) {
  const controller = new AbortController()
  const timeout = setTimeout(() => controller.abort(), 35000)
  try {
    const response = await fetch(path, { method: 'POST', headers, body, signal: controller.signal })
    const data = await response.json()
    if (!response.ok) {
      if (response.status === 401 && path === '/items') connected('')
      throw new Error(data.error)
    }
    return data
  } catch (e) {
    if (e.name === 'TypeError' || e.name === 'AbortError' || e.name === 'SyntaxError')
      throw new Error('未收到回执，请检查电脑是否开启接收，保持本页再重试。')
    throw e
  } finally {
    clearTimeout(timeout)
  }
}
function connected(value) {
  session = value
  $('login').hidden = !!value
  $('compose').hidden = !value
  $('status').lastChild.textContent = value ? '已连接' : '等待连接'
  $('destination').textContent = location.host
  $('pass').value = ''
}
$('login').onsubmit = async (e) => {
  e.preventDefault()
  const button = $('login').querySelector('button')
  button.disabled = true
  try {
    connected((await post('/session', $('pass').value)).session)
    notify('')
  } catch (e) {
    notify(e.message)
  } finally {
    button.disabled = false
  }
}
function update() {
  const size = new Blob([$('content').value]).size
  $('bytes').textContent = (size / 1024).toFixed(1) + ' / 64 KiB'
  $('bytes').classList.toggle('over', size > 65536)
  $('content').classList.toggle('mono', $('code').checked)
  $('send').disabled = picture ? !$('file').files.length : !$('content').value.trim()
}
function tab(show) {
  picture = show
  $('picture').hidden = !show
  $('words').hidden = show
  $('paste').setAttribute('aria-pressed', !show)
  $('pic').setAttribute('aria-pressed', show)
  notify('')
  update()
}
$('paste').onclick = () => tab(false)
$('pic').onclick = () => tab(true)
$('code').onchange = $('content').oninput = () => {
  delete keys.words
  notify('')
  update()
}
$('file').onchange = () => {
  delete keys.picture
  URL.revokeObjectURL(previewURL)
  const file = $('file').files[0]
  notify('')
  $('preview').hidden = true
  if (file && (file.size > 10485760 || !['image/png', 'image/jpeg'].includes(file.type))) {
    notify('请选择不超过 10 MiB 的 PNG 或 JPEG 图片')
    $('file').value = ''
  } else if (file) {
    $('preview').src = previewURL = URL.createObjectURL(file)
    $('preview').hidden = false
  }
  update()
}
$('compose').onsubmit = async (e) => {
  e.preventDefault()
  const field = e.target.querySelector('fieldset')
  const kind = picture ? 'image' : $('code').checked ? 'code' : 'text'
  const body = picture ? $('file').files[0] : new TextEncoder().encode($('content').value)
  if (!picture && body.length > 65536) return notify('文本超过 64 KiB，请精简后重试')
  const slot = picture ? 'picture' : 'words'
  field.disabled = true
  notify('正在等待电脑保存…', true)
  try {
    const receipt = await post('/items', body, {
      'X-Kind': kind,
      'X-Request-Id': requestId(slot),
      'X-Session': session,
    })
    if (!receipt.id) throw new Error('未收到完整回执，请重试')
    delete keys[slot]
    if (picture) {
      $('file').value = ''
      $('file').onchange()
    } else {
      $('content').value = ''
      $('code').checked = false
    }
    const label = { image: '截图', text: '文本', link: '链接', code: '代码' }[receipt.kind]
    notify(
      label +
        '已保存到电脑 · ' +
        new Date(Number(receipt.received)).toLocaleTimeString('zh-CN', { hour12: false }),
      true,
    )
  } catch (e) {
    notify(e.message)
  } finally {
    field.disabled = false
    update()
  }
}
update()
