// Gives the icon fonts of a web build a name that changes with their content.
//
// Flutter ships only the icons a release uses, always under the same file
// name, and browsers keep fonts for weeks. An old copy then has no picture for
// an icon added later, which shows as an empty space in the menu.
//
// Usage: node tool/ci/version_icon_fonts.cjs build/web
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');

function versionIconFonts(root) {
  const manifestPath = path.join(root, 'assets/FontManifest.json');
  const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  const renamed = {};
  for (const { family, fonts } of manifest) {
    if (!/(MaterialIcons|CupertinoIcons)$/.test(family)) continue;
    for (const font of fonts) {
      const file = path.join(root, 'assets', font.asset);
      const hash = createHash('sha256').update(fs.readFileSync(file)).digest('hex').slice(0, 12);
      const { dir, name, ext } = path.posix.parse(font.asset);
      const next = path.posix.join(dir, `${name}.${hash}${ext}`);
      // The old name stays too, for pages opened before this release.
      fs.copyFileSync(file, path.join(root, 'assets', next));
      renamed[`assets/${font.asset}`] = `assets/${next}`;
      font.asset = next;
    }
  }
  if (!Object.keys(renamed).some((name) => name.includes('MaterialIcons'))) {
    throw new Error('No MaterialIcons font in FontManifest.json');
  }
  fs.writeFileSync(manifestPath, JSON.stringify(manifest));
  // The offline copy must hold the font that the manifest names.
  const worker = path.join(root, 'uvilo_sw.js');
  let source = fs.readFileSync(worker, 'utf8');
  for (const [from, to] of Object.entries(renamed)) source = source.replaceAll(`'${from}'`, `'${to}'`);
  fs.writeFileSync(worker, source);
  return renamed;
}

module.exports = { versionIconFonts };
if (require.main === module) console.log(versionIconFonts(process.argv[2] ?? 'build/web'));
