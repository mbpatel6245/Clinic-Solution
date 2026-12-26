// Opens a release build in a real browser and checks how it starts: one loading
// picture until the first page, the offline copy only after that page, opening
// again without a connection, and the Retry screen when Firebase cannot load.
//
// Usage: node tool/app_start_test.cjs build/web
// Run tool/seo/build_pages.cjs on the build first. Where www.gstatic.com is
// blocked, FIREBASE_JS_DIR can point to an unpacked `firebase` npm package.
process.env.PW_EXPERIMENTAL_SERVICE_WORKER_NETWORK_EVENTS = '1';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');

const root = path.resolve(process.argv[2] || 'build/web');
const types = {'.html':'text/html; charset=utf-8','.css':'text/css','.js':'text/javascript','.svg':'image/svg+xml','.json':'application/json','.wasm':'application/wasm'};
const FIREBASE = 'https://www.gstatic.com/firebasejs/';

(async () => {
  let requests = [];
  const server = http.createServer((req, res) => {
    const { pathname } = new URL(req.url, 'http://localhost');
    requests.push(pathname);
    let file = path.join(root, decodeURIComponent(pathname));
    if (!file.startsWith(root) || !fs.existsSync(file) || fs.statSync(file).isDirectory()) file = path.join(root, pathname === '/' ? 'index.html' : 'app.html');
    res.setHeader('Content-Type', types[path.extname(file)] || 'application/octet-stream');
    res.end(fs.readFileSync(file));
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const origin = `http://localhost:${server.address().port}`;
  const browser = await chromium.launch();

  async function visitor({ firebaseBlocked = false } = {}) {
    const context = await browser.newContext({ viewport: { width: 390, height: 844 } });
    if (firebaseBlocked) await context.route(`${FIREBASE}**`, (route) => route.abort());
    else if (process.env.FIREBASE_JS_DIR) {
      await context.route(`${FIREBASE}**`, (route) => route.fulfill({
        path: path.join(process.env.FIREBASE_JS_DIR, path.basename(new URL(route.request().url()).pathname)),
        contentType: 'text/javascript', headers: { 'Access-Control-Allow-Origin': '*' },
      }));
    }
    return context;
  }
  const opened = (page) => page.waitForSelector('#loading', { state: 'detached', timeout: 60000 });

  try {
    const context = await visitor();
    // The links used in emails, and a public page.
    for (const [route, title] of [['/auth-action?mode=verifyEmail&oobCode=test', /\S/], ['/login', /^Sign in/], ['/privacy', /Privacy/]]) {
      const page = await context.newPage();
      await page.goto(origin + route);
      await opened(page);
      assert.match(await page.title(), title, route);
      assert.equal(await page.locator('#legal-text').count(), 0, `${route} shows the app`);
      await page.close();
    }
    console.log('PASS: email links and public pages open in the app.');

    const first = await visitor();
    requests = [];
    const page = await first.newPage();
    const loadingTexts = new Set();
    await page.exposeFunction('sawLoading', (text) => loadingTexts.add(text));
    await page.addInitScript(() => new MutationObserver(() => {
      const text = document.querySelector('#loading:not([hidden]) span')?.textContent;
      if (text) window.sawLoading(text);
    }).observe(document, { subtree: true, childList: true, attributes: true, characterData: true }));
    await page.goto(`${origin}/login`);
    await opened(page);
    assert.equal(requests.includes('/uvilo_sw.js'), false, 'the offline copy must wait for the first page');
    assert.deepEqual([...loadingTexts], ['Opening Uvilo…']);
    const late = requests.filter((name) => /NotoSans|\/catalog\//.test(name));
    assert.deepEqual(late, [], 'other languages must wait for the first page');
    console.log('PASS: one loading picture, and the offline copy waits for the first page.');

    // Exactly one renderer: the others would be megabytes nobody uses.
    const wanted = ['/main.dart.js', '/canvaskit.wasm', '/InterVariable.ttf', '/firebase-auth.js'];
    let kept = [];
    const ready = () => wanted.every((name) => kept.filter((url) => url.endsWith(name)).length === 1);
    for (let i = 0; i < 60 && !ready(); i++) {
      await page.waitForTimeout(500);
      kept = await page.evaluate(async () => {
        const urls = [];
        for (const name of await caches.keys()) urls.push(...(await (await caches.open(name)).keys()).map((r) => r.url));
        return urls;
      });
    }
    assert.ok(ready(), `the offline copy is complete: ${kept.join(' ')}`);
    await page.close();
    await first.unrouteAll();
    await first.setOffline(true);
    const offline = await first.newPage();
    await offline.goto(`${origin}/login`);
    await opened(offline);
    assert.match(await offline.title(), /^Sign in/);
    console.log('PASS: opens without a connection after one visit.');

    const reader = await (await visitor()).newPage();
    await reader.goto(`${origin}/login`);
    await opened(reader);
    await reader.waitForTimeout(1500);
    const placeholder = reader.locator('flt-semantics-placeholder');
    if (await placeholder.count()) await placeholder.dispatchEvent('click');
    requests = [];
    await reader.getByRole('button', { name: 'Gujarati' }).click({ timeout: 10000 });
    const gu = JSON.parse(fs.readFileSync(path.join(root, 'assets/lib/l10n/catalog/gu.json'), 'utf8'));
    await reader.getByText(gu['brand.by'].split('{company}').find((part) => part.trim()).trim()).first().waitFor({ timeout: 15000 });
    assert.deepEqual(requests.filter((name) => name.includes('/catalog/')), ['/assets/lib/l10n/catalog/gu.json']);
    console.log('PASS: a chosen language loads its own texts only.');

    if (process.env.SHOT) await reader.screenshot({ path: process.env.SHOT });
    const blocked = await (await visitor({ firebaseBlocked: true })).newPage();
    await blocked.goto(`${origin}/login`);
    await opened(blocked);
    await blocked.waitForSelector('flt-semantics-placeholder', { state: 'attached' });
    await blocked.locator('flt-semantics-placeholder').dispatchEvent('click');
    await blocked.getByRole('button', { name: 'Retry' }).waitFor({ timeout: 10000 });
    console.log('PASS: a failed start shows the Retry button.');
  } finally {
    await browser.close();
    server.close();
  }
})().catch((error) => { console.error(error); process.exitCode = 1; });
