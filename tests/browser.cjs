// Run from the repository root after moon build --target native.
const { chromium } = require('playwright')
const { spawn } = require('node:child_process')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const { setTimeout: sleep } = require('node:timers/promises')
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'jzy-ui-'))
const inbox = 'http://127.0.0.1:17860',
  sender = 'http://127.0.0.1:17861'
const exe = path.resolve(process.argv[2] || '_build/native/debug/build/cmd/jiezheyong/jiezheyong.exe')
const example = 'examples/compile.png'
const code =
  '#include <stdio.h>\nint main(void) {\n\tint a, b;\n\n\t// 读取两个整数\n\tscanf("%d %d", &a, &b);\n\tprintf("%d\\n", a + b)\n\treturn 0;\n}\n'
let proc, browser
async function launch() {
  proc = spawn(exe, [], {
    cwd: root,
    windowsHide: true,
    stdio: 'inherit',
    env: {
      ...process.env,
      JZY_BIND: '127.0.0.1',
      JZY_DATA: root + '/data',
      JZY_EXPORT: root + '/saved',
      JZY_DEMO: '0',
    },
  })
  for (let n = 0; n < 50; n++) {
    await sleep(100)
    if (proc.exitCode !== null) throw Error('Start failed. Check ports 17860 and 17861.')
    if (
      await fetch(inbox)
        .then((r) => r.ok)
        .catch(() => false)
    )
      return
  }
  throw Error('Startup timeout')
}
async function stop() {
  if (proc?.exitCode === null) {
    const exit = new Promise((res) => proc.once('exit', res))
    proc.kill()
    await exit
  }
}
async function run() {
  await launch()
  browser = await chromium.launch()
  const desktop = await browser.newPage({ viewport: { width: 1360, height: 990 }, locale: 'zh-CN' })
  const phone = await browser.newPage({
    viewport: { width: 390, height: 844 },
    isMobile: true,
    hasTouch: true,
    locale: 'zh-CN',
  })
  const errors = []
  for (const page of [desktop, phone]) {
    page.setDefaultTimeout(6500)
    page.on('pageerror', (e) => {
      errors.push(e.message)
      console.error(e)
    })
  }
  const capture = process.env.JZY_CAPTURE === '1'
  if (capture) {
    fs.mkdirSync('examples', { recursive: true })
    fs.mkdirSync('docs', { recursive: true })
    await desktop.setViewportSize({ width: 580, height: 230 })
    await desktop.setContent(
      '<body style="background:#172238;color:#dce5fd;padding:14px 18px;font:17px/1.55 Consolas"><div style="border-bottom:1px solid #394459;padding-bottom:12px;color:#ff857f;font:bold 19px Microsoft Yahei">● &nbsp;编译错误 <span style="float:right;color:#8da1bf;font:16px Consolas">main.c</span></div><pre style="font:inherit">main.c:7:24: <b style="color:#ff8c82">error:</b> expected ‘;’ before ‘return’\n<span style="color:#889ab8"> 7 │</span>    printf("%d\\n", a + b)\n<span style="color:#889ab8">   │</span>                         <b style="color:#ff986e">^</b>\n<span style="color:#889ab8"> 8 │</span>    return 0;</pre>',
    )
    await desktop.screenshot({ path: example })
    await desktop.setViewportSize({ width: 1360, height: 990 })
  }
  await desktop.goto(inbox)
  await desktop.waitForSelector('#pin:not(:empty)')
  const pin = await desktop.textContent('#pin')
  await phone.goto(sender)
  await phone.fill('#pass', pin)
  if (capture) await phone.screenshot({ path: 'docs/connect.png' })
  await phone.click('#login button')
  async function send() {
    const response = phone.waitForResponse(sender + '/items')
    await phone.click('#send')
    const r = await response
    assert.equal(r.status(), 200)
    await phone.waitForFunction(() => document.querySelector('#message').textContent.includes('已保存到电脑'))
  }
  await phone.click('#pic')
  await phone.setInputFiles('#file', example)
  await send()
  await phone.click('#paste')
  await phone.fill('#content', 'https://pintia.cn/problem-sets/994805342720868352')
  await send()
  await phone.fill('#content', code)
  await phone.check('#code')
  if (capture) {
    await phone.evaluate(() => {
      document.querySelector('#content').scrollTop = 0
    })
    await phone.screenshot({ path: 'docs/send.png' })
  }
  await send()
  await desktop.waitForSelector('article.code')
  await desktop.waitForFunction(() => document.querySelector('.thumb')?.naturalWidth > 0)
  await desktop.waitForFunction(() => document.querySelector('#qr')?.naturalWidth > 0)
  if (capture) await desktop.screenshot({ path: 'docs/inbox.png', fullPage: true })
  assert.equal(await desktop.locator('article').count(), 3)
  assert.equal(await desktop.textContent('.domain'), 'pintia.cn')
  assert.ok((await desktop.textContent('article.image .meta')).includes('580 × 230'))
  assert.ok((await desktop.textContent('article.code .meta')).includes('C'))
  assert.ok((await desktop.locator('article.code .preproc').count()) >= 1)
  await desktop.fill('#search', 'pintia')
  assert.equal(await desktop.locator('article').count(), 1)
  await desktop.fill('#search', '')
  assert.equal(await desktop.locator('article').count(), 3)
  await desktop.click('#exportZip')
  await desktop.waitForSelector('dialog .path')
  const zipPath = await desktop.textContent('dialog .path')
  assert.ok(zipPath.endsWith('.zip') && fs.existsSync(zipPath))
  await desktop.click('#close')
  await desktop.click('.expand')
  assert.equal(await desktop.textContent('.full'), code)
  await desktop.click('#close')
  await desktop.evaluate(() => Object.defineProperty(navigator, 'clipboard', { value: undefined }))
  await desktop.click('.code .accent')
  assert.equal(await desktop.inputValue('dialog textarea'), code)
  await desktop.click('#close')
  for (let n = 0; n < 2; n++) {
    await desktop.click('.image .accent')
    await desktop.waitForSelector('dialog .path')
    await desktop.click('#close')
  }
  assert.equal(fs.readdirSync(root + '/saved').filter((f) => f.endsWith('.png')).length, 2)
  for (const f of fs.readdirSync(root + '/saved').filter((f) => f.endsWith('.png')))
    assert.deepEqual(fs.readFileSync(root + '/saved/' + f), fs.readFileSync(example))
  await desktop.click('.image .outline')
  await desktop.click('#completed')
  await desktop.click('.image .outline')
  await desktop.click('#pending')
  await desktop.click('.image .remove')
  await desktop.click('.danger')
  await desktop.waitForSelector('article.image', { state: 'detached' })
  assert.equal(fs.readdirSync(root + '/saved').filter((f) => f.endsWith('.png')).length, 2)
  assert.equal(fs.readdirSync(root + '/data/images').length, 0)
  console.log('PTA flow, fallback copy, restore and duplicate image export passed')
  assert.equal((await fetch(sender + '/items')).status, 404)
  assert.equal((await fetch(inbox + '/items')).status, 403)
  assert.equal((await fetch(sender + '/delete', { method: 'POST', headers: { Origin: sender } })).status, 404)
  assert.equal(
    (await fetch(sender + '/session', { method: 'POST', body: pin, headers: { Origin: inbox } })).status,
    403,
  )
  await desktop.click('#power')
  await desktop.waitForSelector('#power[aria-checked=false]')
  assert.equal(
    await fetch(sender)
      .then(() => true)
      .catch(() => false),
    false,
  )
  await desktop.click('#power')
  await desktop.waitForSelector('#power[aria-checked=true]')
  await phone.fill('#content', 'session expired')
  await phone.click('#send')
  await phone.waitForSelector('#pass')
  assert.equal(await phone.inputValue('#content'), 'session expired')
  await phone.fill('#pass', await desktop.textContent('#pin'))
  await phone.click('#login button')
  await send()
  await desktop.waitForSelector('article.text')
  await desktop.click('.code .outline')
  await desktop.waitForSelector('article.code', { state: 'detached' })
  await stop()
  await launch()
  await desktop.reload()
  await desktop.waitForSelector('article.text')
  await desktop.click('#completed')
  await desktop.waitForSelector('article.code')
  // Two identical deliveries compete for the last slot in the same store.
  const currentPin = await desktop.textContent('#pin')
  const login = await fetch(sender + '/session', { method: 'POST', headers: { Origin: sender }, body: currentPin })
  const { session } = await login.json()
  const submit = (n, body = 'example ' + n) =>
    fetch(sender + '/items', {
      method: 'POST',
      body,
      headers: {
        Origin: sender,
        'X-Session': session,
        'X-Kind': 'text',
        'X-Request-Id': n.toString(16).padStart(32, '0'),
      },
    })
  for (let n = 1; n <= 16; n++) assert.equal((await submit(n)).status, 200)
  const results = await Promise.all([submit(17), submit(17)])
  const receipts = await Promise.all(results.map((r) => r.json()))
  assert.ok(receipts[0].id)
  assert.equal(receipts[0].id, receipts[1].id)
  assert.equal((await submit(18)).status, 200) // replace the oldest completed record
  assert.equal((await submit(19)).status, 409)
  assert.equal((await submit(17, 'conflict')).status, 409)
  const snapshot = JSON.parse(fs.readFileSync(root + '/data/index.json'))
  assert.equal(snapshot.items.length, 20)
  assert.equal(snapshot.items.filter((i) => i.kind === 'code').length, 0)
  assert.equal(snapshot.items.filter((i) => i.text === 'example 17').length, 1)
  console.log('Concurrent retries, eviction and all-pending capacity passed')
  assert.deepEqual(errors, [])
  console.log('Isolation, pause/resume, draft retention and restart passed')
}
run()
  .catch((e) => {
    console.error(e)
    process.exitCode = 1
  })
  .finally(async () => {
    await browser?.close()
    await stop()
    console.log('Test directory:', root)
  })
