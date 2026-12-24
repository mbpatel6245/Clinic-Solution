// Checks the homepage Download section: "Coming soon" without a manifest,
// live links from downloads/manifest.json, device highlighting and layout.
// Run: node tool/download_section_test.cjs [webRoot]
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');

const root = path.resolve(process.argv[2] || 'web');
const types = {'.html':'text/html; charset=utf-8','.css':'text/css','.js':'text/javascript','.svg':'image/svg+xml','.png':'image/png','.json':'application/json','.woff2':'font/woff2','.jpg':'image/jpeg','.webp':'image/webp'};
let manifest = null;

const server = http.createServer((req, res) => {
  const pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
  if (pathname === '/downloads/manifest.json') {
    if (!manifest) { res.writeHead(404); res.end('missing'); return; }
    res.writeHead(200, {'Content-Type':'application/json'}); res.end(JSON.stringify(manifest)); return;
  }
  if (pathname === '/flutter_bootstrap.js') { res.writeHead(200, {'Content-Type':'text/javascript'}); res.end(''); return; }
  let file = path.resolve(root, '.' + pathname);
  if (!file.startsWith(root)) { res.writeHead(403); res.end(); return; }
  if (!fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(root, 'index.html');
  res.setHeader('Content-Type', types[path.extname(file)] || 'application/octet-stream');
  let data = fs.readFileSync(file);
  if (path.extname(file) === '.html') data = data.toString().replace('$FLUTTER_BASE_HREF', '/');
  res.end(data);
});

(async () => {
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const origin = `http://127.0.0.1:${server.address().port}`;
  const browser = await chromium.launch();
  const shots = 'build/download-preview';
  fs.mkdirSync(shots, {recursive: true});
  try {
    const errors = [];
    const desktop = await browser.newPage({viewport: {width: 1440, height: 1000},
      userAgent: 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36'});
    desktop.on('pageerror', (e) => errors.push(e.message));
    await desktop.goto(origin + '/');
    const section = desktop.locator('#download');
    await section.scrollIntoViewIfNeeded();
    assert.equal(await section.locator('.app-card').count(), 5);
    assert.deepEqual(await section.locator('h3').evaluateAll((h) => h.map((x) => x.firstChild.textContent.trim())),
      ['Windows', 'macOS', 'Linux', 'Android', 'iPhone & iPad']);
    await desktop.waitForTimeout(300);
    assert.equal(await section.locator('[data-app-link]:not([href])').count(), 5, 'no manifest: all coming soon');
    assert.equal(await section.locator('.app-card.current').getAttribute('data-platform'), 'linux');
    assert.equal(await desktop.getByRole('navigation', {name: 'Main navigation'}).getByRole('link', {name: 'Download'}).count(), 1);

    manifest = {version: '1.0.0', build: '12', platforms: {
      windows: {url: 'uvilo-windows-x64.zip?v=12', file: true, label: 'Download for Windows', note: 'ZIP with uvilo.exe', size: 26214400},
      android: {url: 'uvilo-android.apk?v=12', file: true, label: 'Download APK', note: 'APK file', size: 31457280, version: '1.0.0'},
      macos: {url: 'uvilo-macos.zip?v=12', file: true, label: 'Download for Mac', note: 'ZIP with Uvilo.app', size: 52428800},
      linux: {url: 'uvilo-linux-x64.tar.gz?v=12', file: true, label: 'Download for Linux', note: 'x64 tar.gz', size: 4194304},
      ios: {url: 'javascript:alert(1)', label: 'Bad'},
    }};
    await desktop.reload();
    await desktop.waitForFunction(() => document.querySelectorAll('#download [data-app-link][href]').length === 4);
    const linux = section.locator('[data-platform=linux]');
    assert.equal(await linux.locator('a').getAttribute('href'), `${origin}/downloads/uvilo-linux-x64.tar.gz?v=12`);
    assert.equal(await linux.locator('[data-app-status]').textContent(), 'Version 1.0.0');
    assert.equal(await linux.locator('[data-app-meta]').textContent(), 'x64 tar.gz · 4.0 MB');
    assert.equal(await linux.locator('a').getAttribute('class'), 'button', 'own device gets the primary button');
    assert.equal(await section.locator('[data-platform=ios] a').getAttribute('href'), null, 'unsafe URL ignored');
    await section.screenshot({path: `${shots}/download-1440.png`});

    for (const width of [1024, 768, 390, 320]) {
      await desktop.setViewportSize({width, height: 1000});
      const wide = await desktop.evaluate(() => [...document.querySelectorAll("#download *, .site-header *, .site-footer *")].filter((e) => e.getBoundingClientRect().right > innerWidth + 1).map((e) => e.tagName + "." + e.className + "<" + (e.closest("section")||{}).id + " " + e.parentElement.className));
      assert.deepEqual(wide, [], `overflow at ${width}`);
    }

    const phone = await browser.newPage({viewport: {width: 390, height: 900}, deviceScaleFactor: 2,
      userAgent: 'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Mobile Safari/537.36'});
    await phone.goto(origin + '/#download');
    await phone.waitForFunction(() => document.querySelectorAll('#download [data-app-link][href]').length === 4);
    assert.equal(await phone.locator('.app-card.current').getAttribute('data-platform'), 'android');
    const pc = await browser.newPage({viewport: {width: 1280, height: 900},
      userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36'});
    await pc.goto(origin + '/#download');
    await pc.waitForFunction(() => document.querySelectorAll('#download [data-app-link][href]').length === 4);
    assert.equal(await pc.locator('.app-card.current').getAttribute('data-platform'), 'windows');
    assert.equal(await pc.locator('[data-platform=windows] a').getAttribute('class'), 'button');
    await pc.locator('#download').screenshot({path: `${shots}/download-1280-windows.png`});
    await phone.locator('#download').screenshot({path: `${shots}/download-390.png`});
    assert.equal(await phone.evaluate(() => document.documentElement.dataset.experience || ''), '', 'homepage stays public');
    assert.deepEqual(errors, []);
    console.log('PASS: download cards, manifest links, unsafe URL guard, device highlight, no overflow.');
  } finally {
    await browser.close();
    server.close();
  }
})().catch((error) => { console.error(error); process.exitCode = 1; });
