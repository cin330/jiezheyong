import { icon } from './icons.js'
const $ = (id) => document.getElementById(id)
const admin = document.querySelector('meta[name=admin]').content
const names = { code: '代码', link: '链接', image: '截图', text: '文本' }
const images = new Map()
const allowedClasses = new Set([
  'keyword',
  'type',
  'literal',
  'number-lit',
  'comment',
  'preproc',
  'operator',
  'func',
  'punct',
  'decorator',
])
let state,
  done = false,
  toastTimer,
  revision = 0,
  lastQrAddress = ''
const node = (tag, cls = '', text = '') => {
  const el = document.createElement(tag)
  el.className = cls
  el.textContent = text
  return el
}
function button(label, glyph, click, cls = '') {
  const b = node('button', cls, label)
  if (glyph) b.prepend(icon(glyph))
  b.onclick = click
  return b
}
function toast(message) {
  clearTimeout(toastTimer)
  $('toast').textContent = message
  $('toast').hidden = false
  toastTimer = setTimeout(() => ($('toast').hidden = true), 3400)
}
async function api(path, id = '', method = 'GET') {
  const r = await fetch('/' + path, { method, headers: { 'X-Admin': admin, 'X-Item': id } })
  if (!r.ok) throw new Error((await r.json()).error)
  return path === 'image' ? r.blob() : r.json()
}
function dialog(title, content, actions = []) {
  const modal = $('modal')
  modal.querySelector('h2').textContent = title
  $('details').replaceChildren(content)
  modal.querySelector('.buttons').replaceChildren(...actions)
  if (!modal.open) modal.showModal()
}
const close = () => $('modal').close()
$('close').onclick = close
$('modal').onclick = (e) => {
  if (e.target === $('modal')) close()
}
async function copy(text) {
  try {
    await navigator.clipboard.writeText(text)
    toast('已复制到剪贴板')
  } catch {
    const area = node('textarea', 'mono')
    area.readOnly = true
    area.value = text
    dialog('已选中全文，请手动复制', area)
    area.focus()
    area.select()
  }
}
async function act(path, item) {
  try {
    const result = await api(path, item?.id, 'POST')
    if (path === 'export' || path === 'export-bundle') {
      const title = path === 'export' ? '截图已保存' : 'ZIP 归档已导出'
      const actions = [button('复制路径', 'copy', () => copy(result.path), 'primary')]
      if (path === 'export-bundle') {
        actions.unshift(
          button('复制 Markdown', 'copy', async () => {
            const md = await api('markdown')
            await copy(md.markdown)
          }, 'outline'),
        )
      }
      dialog(title, node('p', 'path', result.path), actions)
      return
    }
    await refresh()
    const tip = {
      done: '已移至已完成',
      restore: '已恢复到待处理',
      delete: '已删除',
      pause: '已关闭发送入口',
      resume: '已开启接收',
      rotate: '已更新口令，手机需重新连接',
    }
    toast(tip[path])
  } catch (e) {
    toast(e.message)
  }
}
function confirm(title, desc, label, callback, danger = false) {
  dialog(title, node('p', '', desc), [
    button('取消', null, close, 'outline'),
    button(
      label,
      null,
      () => {
        close()
        callback()
      },
      danger ? 'danger' : 'primary',
    ),
  ])
}
function timestamp(value) {
  const date = new Date(Number(value))
  const clock = date.toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit', hour12: false })
  return (
    (date.toDateString() === new Date().toDateString()
      ? '今天 '
      : date.getMonth() + 1 + ' 月 ' + date.getDate() + ' 日 ') + clock
  )
}
function imageURL(id) {
  if (!images.has(id))
    images.set(
      id,
      api('image', id).then((blob) => URL.createObjectURL(blob)),
    )
  return images.get(id)
}
function appendSafeTokens(row, htmlLine) {
  const doc = new DOMParser().parseFromString('<div>' + htmlLine + '</div>', 'text/html')
  for (const child of doc.body.firstChild.childNodes) {
    if (child.nodeType === Node.TEXT_NODE) {
      row.append(document.createTextNode(child.textContent))
    } else if (child.nodeType === Node.ELEMENT_NODE && child.tagName === 'SPAN') {
      const cls = allowedClasses.has(child.className) ? child.className : ''
      row.append(node('span', cls, child.textContent))
    }
  }
}
function codePreview(item) {
  const pre = node('pre', 'snippet')
  if (Array.isArray(item.previewHtml) && item.previewHtml.length > 0) {
    item.previewHtml.slice(0, 3).forEach((lineHtml, n) => {
      const row = node('div')
      row.append(node('span', 'number', String(n + 1)))
      appendSafeTokens(row, lineHtml)
      pre.append(row)
    })
    return pre
  }
  item.text
    .split(/\r?\n/)
    .slice(0, 3)
    .forEach((line, n) => {
      const row = node('div')
      row.append(node('span', 'number', String(n + 1)))
      row.append(node('span', '', line))
      pre.append(row)
    })
  return pre
}
function card(i) {
  const row = node('article', i.kind)
  const glyph = node('div', 'glyph')
  glyph.append(icon(i.kind))
  const content = node('div', 'content')
  const head = node('div', 'meta', names[i.kind])
  head.append(node('time', '', timestamp(i.received)))
  const actions = node('div', 'actions')
  content.append(head)
  if (i.kind === 'image') {
    const dims = i.width > 0 && i.height > 0 ? i.width + ' × ' + i.height + ' · ' : ''
    head.append(
      node(
        'small',
        '',
        i.ext.toUpperCase() +
          ' · ' +
          dims +
          (i.size > 1048576 ? (i.size / 1048576).toFixed(1) + ' MiB' : Math.ceil(i.size / 1024) + ' KiB'),
      ),
    )
    const preview = node('img', 'thumb')
    preview.alt = '点击查看原图'
    const zoom = button(
      '',
      null,
      () =>
        dialog('截图原图', preview.cloneNode(), [button('保存到目录', 'save', () => act('export', i), 'primary')]),
      'zoom',
    )
    imageURL(i.id)
      .then((url) => (preview.src = url))
      .catch(() => {
        images.delete(i.id)
        preview.alt = '无法读取图片'
      })
    zoom.append(preview)
    content.append(zoom)
    actions.append(button('保存到目录', 'save', () => act('export', i), 'accent'))
  } else if (i.kind === 'link') {
    const a = node('a', 'domain', i.host)
    a.target = '_blank'
    a.rel = 'noopener noreferrer'
    a.href = i.text.trim()
    const open = () => window.open(a.href, '_blank', 'noopener,noreferrer')
    content.append(a, node('div', 'url', i.text))
    actions.append(button('打开链接', 'open', open, 'accent'))
    const copyBtn = button('', 'copy', () => copy(i.text), 'outline square')
    copyBtn.title = '复制链接'
    copyBtn.setAttribute('aria-label', '复制链接')
    actions.append(copyBtn)
  } else {
    const isCode = i.kind === 'code'
    if (isCode && (i.langLabel || i.lines > 0)) {
      const parts = []
      if (i.langLabel) parts.push(i.langLabel)
      if (i.lines > 0) parts.push(i.lines + ' 行')
      head.append(node('small', '', parts.join(' · ')))
    }
    const show = button(
      '',
      null,
      () =>
        dialog(names[i.kind] + '全文', node('pre', isCode ? 'full mono' : 'full', i.text), [
          button('复制全文', 'copy', () => copy(i.text), 'primary'),
        ]),
      'expand',
    )
    show.title = '查看全文'
    show.append(isCode ? codePreview(i) : node('div', 'lineText', i.text.split(/\r?\n/)[0] || '查看全文'))
    content.append(show)
    if (i.text.split('\n').length > (isCode ? 3 : 1) || i.text.length > 65) {
      head.append(button('查看全文', null, () => show.click(), 'inline'))
    }
    actions.append(button('复制' + names[i.kind], 'copy', () => copy(i.text), 'accent'))
  }
  actions.append(
    button(
      i.done ? '恢复' : '完成',
      i.done ? 'restore' : 'done',
      () => act(i.done ? 'restore' : 'done', i),
      'outline',
    ),
  )
  const remove = button(
    '',
    'delete',
    () =>
      confirm(
        '删除这条' + names[i.kind] + '？',
        '从收件箱删除后无法恢复，已另存的文件会保留。',
        '删除',
        () => act('delete', i),
        true,
      ),
    'square remove',
  )
  remove.setAttribute('aria-label', '删除' + names[i.kind])
  remove.title = '删除'
  actions.append(remove)
  row.append(glyph, content, actions)
  return row
}
function render() {
  if (!state) return
  const { items, active, pin, address } = state
  const local = address.startsWith('http://127.0.0.1:')
  $('power').disabled = false
  $('settings').disabled = false
  $('exportZip').disabled = items.length === 0
  $('power').setAttribute('aria-checked', active)
  $('power').querySelector('span').textContent = active ? '正在接收' : '已暂停'
  $('connect').hidden = !active
  $('qrWrap').hidden = !active
  if (active && lastQrAddress !== address) {
    lastQrAddress = address
    $('qr').src = '/qr.svg?admin=' + encodeURIComponent(admin) + '&v=' + encodeURIComponent(address)
  }
  $('headline').textContent = active ? '从手机发送到电脑' : '已暂停接收'
  $('hint').textContent = !active
    ? '打开右上角开关即可重新接收，手机需使用新口令连接。'
    : local
      ? '本机试用 · 点击下方地址，打开发送页并输入临时口令。'
      : '在同一 Wi-Fi 下，用手机扫码或打开地址，输入临时口令。'
  $('address').href = address
  $('address').textContent = address
  $('pin').textContent = pin
  const pending = items.filter((i) => !i.done).length
  $('pending').querySelector('span').textContent = pending
  $('completed').querySelector('span').textContent = items.length - pending
  $('pending').setAttribute('aria-pressed', !done)
  $('completed').setAttribute('aria-pressed', done)
  $('count').textContent = items.length + ' / 20'
  document.querySelector('progress').value = items.length
  $('alert').hidden = items.length < 20
  $('alert').textContent =
    pending === 20
      ? '全部 20 条都待处理，完成或删除一条后才能继续接收。'
      : '已满 20 条。下次接收将移除最早收到的已完成项。'
  const filter = $('filter').value
  const q = ($('search')?.value || '').trim().toLowerCase()
  const shown = items
    .filter((i) => {
      if (i.done !== done) return false
      if (filter && i.kind !== filter) return false
      if (!q) return true
      return (
        (i.text || '').toLowerCase().includes(q) ||
        (i.host || '').toLowerCase().includes(q) ||
        (i.lang || '').toLowerCase().includes(q) ||
        (i.langLabel || '').toLowerCase().includes(q) ||
        (i.ext || '').toLowerCase().includes(q)
      )
    })
    .reverse()
  for (const [id, url] of images) {
    if (!items.some((i) => i.id === id)) {
      url.then((u) => URL.revokeObjectURL(u)).catch(() => {})
      images.delete(id)
    }
  }
  $('list').replaceChildren(...shown.map(card))
  if (!shown.length) {
    const empty = node('div', 'empty')
    empty.append(
      icon(done ? 'done' : 'inbox'),
      node('h2', '', filter || q ? '没有符合筛选的内容' : done ? '还没有已完成的内容' : '暂无待处理内容'),
    )
    if (filter || q)
      empty.append(
        button(
          '清除筛选',
          null,
          () => {
            $('filter').value = ''
            if ($('search')) $('search').value = ''
            render()
          },
          'accent',
        ),
      )
    else if (!done && active)
      empty.append(
        node(
          'p',
          '',
          local ? '点击上方地址，试着发送一段代码或一张截图。' : '手机发送的截图、链接和文字会出现在这里。',
        ),
      )
    $('list').append(empty)
  }
}
async function refresh() {
  const seq = ++revision
  try {
    const fresh = await api('items')
    if (seq !== revision) return
    if ($('power').disabled || JSON.stringify(state) !== JSON.stringify(fresh)) {
      state = fresh
      render()
    }
  } catch (e) {
    if (seq !== revision) return
    $('alert').hidden = false
    $('alert').textContent = e instanceof TypeError ? '连接已断开，请检查本机服务。正在重试…' : e.message
    $('power').disabled = true
    $('exportZip').disabled = true
    $('power').querySelector('span').textContent = '未连接'
    $('power').setAttribute('aria-checked', false)
    $('connect').hidden = true
    $('qrWrap').hidden = true
  }
}
$('pending').onclick = () => {
  done = false
  render()
}
$('completed').onclick = () => {
  done = true
  render()
}
$('filter').onchange = render
$('search').oninput = render
$('copyAddr').onclick = () => copy(state.address)
$('power').onclick = () => act(state.active ? 'pause' : 'resume')
$('exportZip').onclick = () => act('export-bundle')
$('qrWrap').onclick = () => {
  if (!state?.active) return
  const box = node('div', 'qr-modal')
  const big = node('img', 'qr-large')
  big.src = $('qr').src
  big.alt = '发送地址二维码'
  box.append(big, node('p', 'path', state.address + '  ·  口令 ' + state.pin))
  dialog('手机扫码打开', box, [button('复制地址', 'copy', () => copy(state.address), 'primary')])
}
$('rotate').onclick = () =>
  confirm('更换临时口令？', '当前连接将失效。请在手机上重新输入口令。', '更换口令', () => act('rotate'))
$('settings').onclick = () => {
  const info = node('div', 'info')
  info.append(
    node('h3', '', '用手机连接'),
    node(
      'p',
      '',
      '电脑和手机需在同一可信网络。用启动脚本或 --bind 选择电脑的局域网 IPv4 地址，再用手机扫码或浏览器打开该地址。HTTP 明文传输，请勿发送敏感资料。',
    ),
    node('h3', '', '接收与口令'),
    node('p', '', '手机闲置 10 分钟需重新验证。暂停接收会关闭发送端口，原有记录仍可使用。'),
    node('h3', '', '截图与归档导出目录'),
    node('p', 'path', state?.exportDir || '未连接'),
    node('p', '', '启动时可通过 JZY_EXPORT 指定其他目录。'),
  )
  dialog('接收设置', info)
}
// Connect SSE for real-time updates; keep a fallback timer in case SSE reconnects.
function connectEvents() {
  if (typeof EventSource === 'undefined') return
  const es = new EventSource('/events?admin=' + encodeURIComponent(admin))
  es.addEventListener('sync', () => refresh())
}
refresh()
connectEvents()
setInterval(refresh, 2500)
