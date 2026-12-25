// Fills a folder with the app installers that are already on the website, so
// a release of the downloads site never drops one that this run did not build.
//
// Usage: node tool/ci/keep_downloads.cjs build/downloads [https://uvilo.in/downloads/]
// The folder's manifest.json wins; platforms it does not list come from the website.
const fs = require('node:fs');
const path = require('node:path');
const { pipeline } = require('node:stream/promises');
const { Readable } = require('node:stream');

async function fetchOk(url) {
  for (let attempt = 1; ; attempt += 1) {
    try {
      const response = await fetch(url, { signal: AbortSignal.timeout(300000) });
      if (!response.ok) throw new Error(`${url} answered ${response.status}`);
      return response;
    } catch (error) {
      if (attempt === 4) throw error;
      await new Promise((resolve) => setTimeout(resolve, attempt * 3000));
    }
  }
}

async function keepDownloads(folder, source) {
  fs.mkdirSync(folder, { recursive: true });
  const manifestPath = path.join(folder, 'manifest.json');
  const live = await (await fetchOk(new URL('manifest.json', source))).json();
  const manifest = fs.existsSync(manifestPath) ? JSON.parse(fs.readFileSync(manifestPath, 'utf8')) : live;
  manifest.platforms = { ...live.platforms, ...manifest.platforms };
  fs.writeFileSync(manifestPath, `${JSON.stringify(manifest, null, 2)}\n`);
  const kept = [];
  for (const { file, url, size } of Object.values(manifest.platforms)) {
    if (!file) continue; // An App Store link, not a file of ours.
    const name = url.split('?')[0];
    if (name !== path.basename(name)) throw new Error(`Unexpected download name: ${name}`);
    const target = path.join(folder, name);
    if (!fs.existsSync(target)) {
      const response = await fetchOk(new URL(url, source));
      await pipeline(Readable.fromWeb(response.body), fs.createWriteStream(target));
      kept.push(name);
    }
    const actual = fs.statSync(target).size;
    if (actual !== size) throw new Error(`${name} is ${actual} bytes, but the manifest says ${size}`);
  }
  return kept;
}

module.exports = { keepDownloads };
if (require.main === module) {
  keepDownloads(process.argv[2] ?? 'build/downloads', process.argv[3] ?? 'https://uvilo.in/downloads/')
    .then((kept) => console.log(kept.length ? `Kept from the website: ${kept.join(', ')}` : 'Nothing to keep'))
    .catch((error) => { console.error(error.message); process.exit(1); });
}
