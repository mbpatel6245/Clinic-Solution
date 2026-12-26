#!/usr/bin/env node
// Search-engine pages for the built website.
//
//   node tool/seo/build_pages.cjs build/web [https://uvilo.in]
//
// Every address on uvilo.in is served by one Flutter shell, so without this
// step Google would see the homepage's title, description and canonical URL on
// /privacy, /about, /login and every other route, and treat them all as
// duplicates of the homepage. After `flutter build web` this writes:
//
//   <page>.html   one copy of the shell per public page (privacy, terms, ...)
//                 with its own title, description, canonical URL and preview
//                 tags. web/.htaccess serves /privacy from privacy.html.
//   clinic.html   shell for public clinic pages (/c/<code>): indexable, the
//                 app sets the clinic's name as the title once it loads.
//   app.html      shell for every other app address (sign in, dashboard, ...):
//                 marked noindex so private screens never appear in search.
//   sitemap.xml   the homepage and the public pages, for Search Console.
//
// The legal pages (privacy, terms, refunds, delete-account) also carry their
// text in the HTML, read from privacy_screen.dart. It shows at once, before
// the app has loaded, and store reviewers and link checkers that do not run
// JavaScript can read it. flutter_bootstrap.js removes it when the app opens.
//
// The copies drop the homepage's marketing markup and structured data, so the
// app routes also download less HTML before Flutter starts.
'use strict';

const fs = require('fs');
const path = require('path');
const { pathToFileURL } = require('url');

const buildDir = path.resolve(process.argv[2] || 'build/web');
const site = (process.argv[3] || 'https://uvilo.in').replace(/\/+$/, '');

// Public pages. Keep in step with the public routes in
// lib/ui/navigation/navigation.dart and the page titles in
// lib/ui/navigation/page_titles.dart.
const PAGES = [
  {
    route: 'about',
    title: 'About Uvilo and support | Orbyteza Tech LLP',
    description: 'Uvilo is clinic management software made in India by Orbyteza Tech LLP. Product support, privacy grievance contact, supported devices and languages.',
    priority: '0.7',
  },
  {
    route: 'contact',
    title: 'Contact Uvilo sales and support',
    description: 'Talk to the Uvilo team about plans for your clinic, the Network plan, onboarding, moving existing patient records, or product support.',
    priority: '0.7',
  },
  {
    route: 'find',
    title: 'Find a doctor or clinic near you | Uvilo',
    description: 'Search clinics and doctors that use Uvilo, see their timings and services, and book an appointment online.',
    priority: '0.8',
  },
  {
    route: 'privacy',
    legal: { heading: 'Privacy policy', sections: 'privacySections' },
    title: 'Privacy policy | Uvilo',
    description: 'How Uvilo and Orbyteza Tech LLP collect, use, store and protect clinic and patient information, and how to exercise your privacy rights.',
    priority: '0.4',
  },
  {
    route: 'terms',
    legal: { heading: 'Terms of service', sections: 'termsSections' },
    title: 'Terms of service | Uvilo',
    description: 'The terms that apply when clinics, staff and patients use Uvilo clinic management software and the patient portal.',
    priority: '0.4',
  },
  {
    route: 'refunds',
    legal: { heading: 'Cancellation and refund policy', sections: 'refundSections' },
    title: 'Cancellation and refund policy | Uvilo',
    description: 'How Uvilo subscription plans renew, how to cancel, and when payments for Uvilo plans are refunded.',
    priority: '0.3',
  },
  {
    route: 'delete-account',
    legal: { heading: 'Delete your Uvilo account', sections: 'deleteAccountSections' },
    title: 'Delete your Uvilo account and data',
    description: 'How patients and clinic staff can ask Uvilo to delete their account and personal data, and what is kept to meet legal record-keeping rules.',
    priority: '0.3',
  },
];

const escapeAttr = (value) =>
  String(value).replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

function replaceOnce(html, pattern, replacement, label) {
  if (!pattern.test(html)) throw new Error(`index.html has no ${label}; update tool/seo/build_pages.cjs`);
  return html.replace(pattern, () => replacement);
}

function setMeta(html, attr, key, value) {
  const pattern = new RegExp(`<meta ${attr}="${key.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}" content="[^"]*">`);
  return replaceOnce(html, pattern, `<meta ${attr}="${key}" content="${escapeAttr(value)}">`, `${attr}=${key} tag`);
}

// Reads the legal text from the app's own source, so there is one copy to
// edit. Stops the build on anything it does not understand, so a page is never
// published with part of its text missing.
const LEGAL_SOURCE = path.join(__dirname, '../../lib/features/account/presentation/privacy_screen.dart');

function readLegal(source) {
  const fail = (what) => {
    throw new Error(`privacy_screen.dart: ${what}; update tool/seo/build_pages.cjs`);
  };
  const find = (pattern, what) => (source.match(pattern) || fail(`no ${what}`))[1];
  const values = {
    companyLegalName: find(/const companyLegalName = '([^']+)';/, 'companyLegalName'),
    privacyContactEmail: find(/const privacyContactEmail = String\.fromEnvironment\([^;]*?defaultValue: '([^']+)'/, 'privacyContactEmail'),
  };
  const text = (literal) => literal.replace(/\\(.)|\$(\w+)|\$/g, (match, escaped, name) => {
    if (escaped !== undefined) return /['"$\\]/.test(escaped) ? escaped : fail(`unknown escape ${match}`);
    return values[name] || fail(`unknown value ${match}`);
  });
  const sections = (name) => {
    const list = find(new RegExp(`const ${name} = <LegalSection>\\[\\n([\\s\\S]*?)\\n\\];`), name);
    const result = [];
    let fields = null;
    let joined = false; // the previous token was a string, so the next one continues it
    for (const token of list.match(/\/\/[^\n]*|'(?:\\.|[^'\\\n])*'|\S/g) || []) {
      if (token.startsWith('//')) continue;
      if (token === '(' && !fields) fields = [];
      else if (token === ')' && fields) {
        if (fields.length !== 2) fail(`a section in ${name} without a title and text`);
        result.push(fields);
        fields = null;
      } else if (fields && token.length > 1) {
        if (joined) fields[fields.length - 1] += text(token.slice(1, -1));
        else fields.push(text(token.slice(1, -1)));
        joined = true;
        continue;
      } else if (token !== ',') fail(`unexpected ${token} in ${name}`);
      joined = false;
    }
    if (fields || !result.length) fail(`${name} is empty or not closed`);
    return result;
  };
  return { company: values.companyLegalName, updated: find(/const legalUpdated = '([^']+)';/, 'legalUpdated'), sections };
}

function addLegalText(html, { heading, sections }, legal) {
  const body = legal.sections(sections)
    .map(([title, text]) => `      <h2>${escapeAttr(title)}</h2>\n      <p>${escapeAttr(text)}</p>\n`)
    .join('');
  const main = `<main id="legal-text">\n    <article>\n      <h1>${escapeAttr(heading)}</h1>\n`
    + `      <p>Uvilo by ${escapeAttr(legal.company)} · Last updated ${escapeAttr(legal.updated)}</p>\n${body}    </article>\n  </main>\n`;
  // The page is readable without JavaScript, so the homepage's note is dropped.
  return replaceOnce(html, /<noscript>[\s\S]*?<\/noscript>\n/, main, '<noscript> note');
}

function shell(base, { title, description, url, robots, breadcrumb }) {
  let html = base;
  html = replaceOnce(html, /<title>[\s\S]*?<\/title>/, `<title>${escapeAttr(title)}</title>`, '<title>');
  html = setMeta(html, 'name', 'description', description);
  html = setMeta(html, 'name', 'robots', robots);
  html = setMeta(html, 'property', 'og:title', title);
  html = setMeta(html, 'property', 'og:description', description);
  html = setMeta(html, 'name', 'twitter:title', title);
  html = setMeta(html, 'name', 'twitter:description', description);

  // Canonical, hreflang and og:url name this page, or are dropped where the
  // address is not known ahead of time (clinic pages, private app screens).
  const linkTags = /  <link rel="canonical" href="[^"]*">\n  <link rel="alternate" hreflang="en-IN" href="[^"]*">\n  <link rel="alternate" hreflang="x-default" href="[^"]*">\n/;
  const ogUrl = /  <meta property="og:url" content="[^"]*">\n/;
  if (url) {
    const u = escapeAttr(url);
    html = replaceOnce(html, linkTags,
      `  <link rel="canonical" href="${u}">\n  <link rel="alternate" hreflang="en-IN" href="${u}">\n  <link rel="alternate" hreflang="x-default" href="${u}">\n`,
      'canonical link block');
    html = replaceOnce(html, ogUrl, `  <meta property="og:url" content="${u}">\n`, 'og:url');
  } else {
    html = replaceOnce(html, linkTags, '', 'canonical link block');
    html = replaceOnce(html, ogUrl, '', 'og:url');
  }

  // Homepage-only parts: structured data, the hero image preload and the
  // marketing page itself (marketing.js copes with its absence).
  const data = breadcrumb
    ? `  <script type="application/ld+json">${JSON.stringify(breadcrumb)}</script>\n`
    : '';
  html = replaceOnce(html, /  <!-- seo:structured-data -->[\s\S]*?<!-- \/seo:structured-data -->\n/, data, 'structured data block');
  html = replaceOnce(html, /  <link rel="preload" href="images\/home-care-photo[^>]*>\n/, '', 'hero image preload');
  html = replaceOnce(html, /  <link rel="stylesheet" href="marketing.css">\n/, `  <link rel="stylesheet" href="marketing.css">\n${earlyDownloads}`, 'stylesheet');
  html = replaceOnce(html, /<main id="marketing">[\s\S]*?<\/main>\n/, '', 'marketing <main>');
  html = html.replace('<html lang="en">', '<html lang="en" data-experience="app">');
  return html;
}

// The app's own code is found only after three smaller files have arrived one
// after another, and the Firebase code only once the app runs. Naming them in
// the page lets the browser fetch all of it at once.
const FIREBASE_PARTS = ['app', 'app-check', 'auth', 'firestore-pipelines', 'messaging'];
function appDownloads() {
  const tags = ['flutter_bootstrap.js', 'main.dart.js']
    .map((file) => `  <link rel="preload" href="${file}" as="script">\n`);
  const version = firebaseSdkVersion();
  if (version) {
    for (const part of FIREBASE_PARTS) {
      tags.push(`  <link rel="modulepreload" href="https://www.gstatic.com/firebasejs/${version}/firebase-${part}.js" crossorigin="anonymous">\n`);
    }
  } else {
    console.warn('Firebase SDK version not found: pages open without its early download.');
  }
  return tags.join('');
}

// The version this build's firebase_core_web package asks for.
function firebaseSdkVersion() {
  try {
    const root = path.resolve(__dirname, '../..');
    const configPath = path.join(root, '.dart_tool/package_config.json');
    const { packages } = JSON.parse(fs.readFileSync(configPath, 'utf8'));
    const { rootUri } = packages.find((p) => p.name === 'firebase_core_web');
    const base = new URL(`${rootUri}/`, pathToFileURL(configPath));
    const source = fs.readFileSync(new URL('lib/src/firebase_sdk_version.dart', base), 'utf8');
    return source.match(/supportedFirebaseJsSdkVersion = '([\d.]+)'/)?.[1] ?? null;
  } catch {
    return null;
  }
}
const earlyDownloads = appDownloads();

function main() {
  const indexPath = path.join(buildDir, 'index.html');
  const base = fs.readFileSync(indexPath, 'utf8');
  const legal = readLegal(fs.readFileSync(LEGAL_SOURCE, 'utf8'));
  const written = [];
  const write = (name, html) => {
    fs.writeFileSync(path.join(buildDir, name), html);
    written.push(name);
  };

  for (const page of PAGES) {
    const url = `${site}/${page.route}`;
    const html = shell(base, {
      title: page.title,
      description: page.description,
      url,
      robots: 'index, follow, max-image-preview:large, max-snippet:-1',
      breadcrumb: {
        '@context': 'https://schema.org',
        '@type': 'BreadcrumbList',
        itemListElement: [
          { '@type': 'ListItem', position: 1, name: 'Uvilo', item: `${site}/` },
          { '@type': 'ListItem', position: 2, name: page.title.split(' | ')[0], item: url },
        ],
      },
    });
    write(`${page.route}.html`, page.legal ? addLegalText(html, page.legal, legal) : html);
  }

  write('clinic.html', shell(base, {
    title: 'Clinic on Uvilo: timings, doctors and online booking',
    description: 'See this clinic’s doctors, timings and services, and book an appointment online with Uvilo.',
    url: null,
    robots: 'index, follow, max-image-preview:large, max-snippet:-1',
  }));

  write('app.html', shell(base, {
    title: 'Uvilo',
    description: 'Sign in to Uvilo, the clinic workspace for doctors, staff and patients.',
    url: null,
    robots: 'noindex, follow',
  }));

  const today = new Date().toISOString().slice(0, 10);
  const urls = [{ loc: `${site}/`, priority: '1.0', changefreq: 'weekly' }]
    .concat(PAGES.map((p) => ({ loc: `${site}/${p.route}`, priority: p.priority, changefreq: 'monthly' })));
  const sitemap = '<?xml version="1.0" encoding="UTF-8"?>\n'
    + '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n'
    + urls.map((u) => `  <url>\n    <loc>${u.loc}</loc>\n    <lastmod>${today}</lastmod>\n    <changefreq>${u.changefreq}</changefreq>\n    <priority>${u.priority}</priority>\n  </url>\n`).join('')
    + '</urlset>\n';
  write('sitemap.xml', sitemap);

  console.log(`SEO pages in ${buildDir}: ${written.join(', ')}`);
}

if (require.main === module) main();

module.exports = { readLegal };
