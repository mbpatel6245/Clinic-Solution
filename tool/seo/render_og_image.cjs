// Renders tool/seo/og_image.html to web/images/og-uvilo.jpg (1200x630),
// the picture link previews show for uvilo.in. Needs Playwright + Chromium.
const path = require('path');
const { chromium } = require('playwright');

(async () => {
  const root = path.resolve(__dirname, '..', '..');
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });
  await page.goto('file://' + path.join(__dirname, 'og_image.html'));
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: path.join(root, 'web', 'images', 'og-uvilo.jpg'), type: 'jpeg', quality: 86 });
  await browser.close();
})();
