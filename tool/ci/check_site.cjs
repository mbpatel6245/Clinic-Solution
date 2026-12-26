// Checks that a copy of the website answers like uvilo.in must: the right page
// for each address, redirects, browser protections and caching.
//
// Usage: node tool/ci/check_site.cjs https://uvilo-web.web.app [commit]
// In CI it runs against the local Hosting emulator, after build_pages.cjs.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const origin = (process.argv[2] || 'http://127.0.0.1:5000').replace(/\/+$/, '');
const commit = process.argv[3];
const local = /^http:\/\/(127\.0\.0\.1|localhost)/.test(origin);

const get = async (address, options = {}) => {
  for (let attempt = 1; ; attempt += 1) {
    try {
      return await fetch(origin + address, { redirect: 'manual', signal: AbortSignal.timeout(30000), ...options });
    } catch (error) {
      if (attempt === 4) throw error;
      await new Promise((resolve) => setTimeout(resolve, attempt * 2000));
    }
  }
};

const failures = [];
const check = async (name, body) => {
  try {
    await body();
    console.log(`ok   ${name}`);
  } catch (error) {
    failures.push(name);
    console.log(`FAIL ${name}\n     ${error.message.replace(/\n/g, '\n     ')}`);
  }
};

const page = (address, title, robots) => check(`${address} is its own page`, async () => {
  const response = await get(address);
  assert.equal(response.status, 200);
  assert.match(response.headers.get('content-type'), /^text\/html/);
  assert.match(response.headers.get('cache-control'), /no-store/);
  const html = await response.text();
  assert.match(html.match(/<title>([\s\S]*?)<\/title>/)[1], title);
  assert.match(html.match(/<meta name="robots" content="([^"]*)"/)[1], robots);
});

const redirect = (address, status, target) => check(`${address} goes to ${target}`, async () => {
  const response = await get(address);
  assert.equal(response.status, status);
  assert.equal(response.headers.get('location').replace(origin, ''), target);
});

const header = (address, name, value) => check(`${address} sends ${name}`, async () => {
  const response = await get(address);
  assert.equal(response.status, 200);
  const actual = response.headers.get(name);
  if (value instanceof RegExp) assert.match(actual ?? '', value);
  else assert.equal(actual, value);
  await response.body?.cancel();
});

(async () => {
  await page('/', /Uvilo/, /^index/);
  await page('/privacy', /^Privacy policy/, /^index/);
  await page('/terms', /^Terms of service/, /^index/);
  await page('/refunds', /refund/i, /^index/);
  await page('/delete-account', /^Delete your Uvilo account/, /^index/);
  await page('/about', /^About Uvilo/, /^index/);
  await page('/contact', /^Contact Uvilo/, /^index/);
  await page('/find', /^Find a doctor/, /^index/);
  await page('/c/some-clinic', /^Clinic on Uvilo/, /^index/);
  await page('/login', /^Uvilo$/, /^noindex/);
  await page('/any/other/screen?tab=1', /^Uvilo$/, /^noindex/);
  // The offline copy stores this address: a redirect here would break it.
  await page('/index.html', /Uvilo/, /^index/);

  await redirect('/privacy.html', 301, '/privacy');
  await redirect('/app.html', 301, '/app');
  await redirect('/privacy/', 301, '/privacy');
  await redirect('/c/some-clinic/?from=qr', 301, '/c/some-clinic?from=qr');
  await redirect('/downloads/uvilo-macos.zip?v=3', 302, 'https://uvilo-downloads.web.app/uvilo-macos.zip?v=3');
  await redirect('/downloads/manifest.json', 302, 'https://uvilo-downloads.web.app/manifest.json');
  await check('a double slash never leads to another website', async () => {
    const response = await get('//example.com/');
    const target = new URL(response.headers.get('location') ?? '/', origin);
    assert.equal(target.host, new URL(origin).host);
  });

  const site = JSON.parse(fs.readFileSync(path.join(__dirname, '../../firebase.hosting.json'), 'utf8'))
    .hosting.find((entry) => entry.site === 'uvilo-web');
  for (const { key, value } of site.headers.find((entry) => entry.source === '**').headers) {
    // Google sets its own, stricter value on every web.app address.
    if (key === 'Strict-Transport-Security' && origin.endsWith('.web.app')) continue;
    await header('/privacy', key, value);
  }
  // web/.htaccess holds the same policy while HostGator still serves the site.
  await check('Firebase and HostGator use the same Content-Security-Policy', () => {
    const htaccess = fs.readFileSync(path.join(__dirname, '../../web/.htaccess'), 'utf8');
    const headers = site.headers.find((entry) => entry.source === '**').headers;
    const firebase = headers.find((entry) => entry.key === 'Content-Security-Policy').value;
    assert.equal(firebase.replace(' https://uvilo-downloads.web.app', ''),
      htaccess.match(/Content-Security-Policy "([^"]+)"/)[1]);
  });

  await header('/main.dart.js', 'cache-control', 'no-cache, must-revalidate');
  await header('/main.dart.js', 'content-type', /javascript/);
  await header('/canvaskit/canvaskit.wasm', 'content-type', 'application/wasm');
  await header('/canvaskit/canvaskit.wasm', 'cache-control', 'no-cache, must-revalidate');
  await header('/assets/fonts/MaterialIcons-Regular.otf', 'cache-control', 'no-cache, must-revalidate');
  await header('/favicon.png', 'cache-control', 'max-age=2592000');
  await header('/uvilo.svg', 'cache-control', 'max-age=604800');
  await header('/robots.txt', 'cache-control', 'public, max-age=3600');
  await header('/sitemap.xml', 'content-type', /xml/);
  await header('/version.json', 'x-robots-tag', 'noindex');

  // The local emulator does not serve parts of a file; iPhones need them.
  if (!local) {
    await check('the video can be played in parts', async () => {
      const response = await get('/videos/uvilo-explainer-v2.mp4', { headers: { Range: 'bytes=0-99' } });
      assert.equal(response.status, 206);
      assert.equal((await response.arrayBuffer()).byteLength, 100);
    });
  }
  if (commit) {
    await check('the site shows this release', async () => {
      let live;
      for (let attempt = 0; attempt < 6 && live !== commit; attempt += 1) {
        if (attempt) await new Promise((resolve) => setTimeout(resolve, 5000));
        live = (await (await get('/deployment.txt')).text()).trim();
      }
      assert.equal(live, commit);
    });
  }

  if (failures.length) {
    console.log(`\n${failures.length} checks failed on ${origin}`);
    process.exit(1);
  }
  console.log(`\nAll checks passed on ${origin}`);
})();
