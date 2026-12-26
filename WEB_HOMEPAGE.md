# Public web homepage

The website root serves a lightweight, responsive marketing page without loading
Flutter or Firebase. The website uses full-page /login and /register links to start Flutter at the
selected screen. Existing hash links also load the application. Returning
through browser history to a public anchor reloads the public page cleanly.

Native app entry and routing are unchanged. Installed web-app shortcuts retain
login as their starting URL through web/manifest.json.

- web/index.html: public content, existing app loading element, metadata.
- web/marketing.css: responsive styles and reduced-motion support.
- web/marketing.js: app handoff without starting Firebase on the public page.
- web/flutter_bootstrap.js: Flutter startup, loaded only for app routes. Shows one
  loading picture until the first page is ready, then starts the offline copy
  (web/uvilo_sw.js). Starting the offline copy earlier doubles the opening time.

The page follows the Uvilo Figma design: hero, care journey, six feature cards,
clinic and patient sections, plans, app downloads, setup steps and questions.
Rules for its text:

- Describe only what a clinic can do in the app today. Mark sample data as
  sample. No customer counts, clinical outcomes or compliance claims.
- Plans, AI credits and prices must match `docs/release/billing-plans.json` and
  **All clinics > Paid services > AI credits**.
- Say that Uvilo checks new clinics before they open.
- Device requirements must match the builds (`minSdk`, the iOS and macOS
  deployment targets).

Browser verification requires Playwright and Chromium (or an installed Chrome
selected with CLINIC_BROWSER_CHANNEL=chrome). Run:

    node tool/marketing_page_test.cjs

The test checks the public page at five widths, feature layout, that the FAQ data for search engines matches the page, login and
registration handoff, browser Back and direct application links. It stubs the
Flutter bootstrap to test routing independently of authentication or network.
Run it against build/web by supplying that directory as the first argument.
A Flutter release build validates the generated web packaging.

The web router explicitly uses the selected hash/path at startup, because Flutter
is loaded after a public-page click. Native startup still uses /login; this is
covered by test/initial_location_test.dart. Public login and register links navigate to a fresh document so Flutter receives
the intended starting path.

After building, check the real application entry with:

    node tool/marketing_page_test.cjs build/web --real-app

This opens the existing Firebase-backed login screen, checks browser Back, and
opens registration without creating accounts or sending authentication messages.

To check how the app starts (email links, one loading picture, the offline copy,
a failed start), run `node tool/seo/build_pages.cjs build/web` and then
`node tool/app_start_test.cjs build/web`.

## App downloads

The homepage has a Download section (`#download`, linked from the header and
footer) with cards for Windows, macOS, Linux, Android and iPhone & iPad, plus a link to
use Uvilo in the browser. The visitor's own device is highlighted.

Links come from `downloads/manifest.json` on the website, not from this repo.
Until a platform is listed there its card shows "Coming soon". To publish:

1. GitHub → Actions → **Publish app downloads** → Run workflow (or push a tag
   such as `v1.0.1`). It builds the Windows app (zip, with the Visual C++
   runtime DLLs), the macOS app (zip) and the Linux bundle (tar.gz), plus the
   Android APK when the run's `android` box is ticked, uploads them to `/downloads/` over the same cPanel
   SFTP key as the web deploy, then writes the manifest.
2. iPhone & iPad cannot be installed from a website. Once the app is on the
   App Store or TestFlight, paste its link in the run's `ios_url` field.

Notes: the APK uses the release key only when the `ANDROID_KEYSTORE_*`
secrets are set (otherwise the debug key, and a later switch means users
must uninstall first). The Mac app is not notarised, so macOS asks users to
allow it in System Settings → Privacy & Security on first launch. A platform
that fails to build keeps its previous download. Check the section with:

    node tool/download_section_test.cjs

## Search engines and link previews (SEO)

uvilo.in is one Flutter shell for every address, so search metadata is set in
three layers:

1. **web/index.html** (the homepage): keyword title and description,
   canonical `https://uvilo.in/`, Open Graph and Twitter card tags with
   `images/og-uvilo.jpg` (1200x630), and schema.org JSON-LD: Organization,
   WebSite, WebPage, SoftwareApplication (with the Free, Solo and Clinic
   prices) and FAQPage (the FAQ section). Keep prices and FAQ answers in the
   JSON-LD in step with the visible page.
2. **tool/seo/build_pages.cjs** runs after `flutter build web` (deploy and CI)
   and writes `privacy.html`, `terms.html`, `refunds.html`, `about.html`,
   `contact.html`, `find.html`, `delete-account.html` (own title, description,
   canonical, breadcrumb), `clinic.html` for `/c/<code>`, `app.html`
   (`noindex`) for every other app screen, and `sitemap.xml`.
   `web/.htaccess` and `firebase.hosting.json` serve each address from its file. The copies leave out
   the homepage markup, so app screens also load less HTML.
3. **In the app** (`lib/ui/navigation/page_titles.dart`): every route sets its
   browser title, description, robots and canonical through
   `uviloSetPageMeta` in `web/marketing.js`. Clinic pages add their name,
   address, hours and doctors as `MedicalClinic` JSON-LD. Public pages turn
   on Flutter's accessibility tree so their text is in the HTML for search
   engines and screen readers.

When adding a public page, add it to `PAGES` in `tool/seo/build_pages.cjs`,
`publicPageMeta` in `page_titles.dart` and the page lists in `web/.htaccess` and
`firebase.hosting.json`.

`web/robots.txt` points to the sitemap. The preview image is rendered from
`tool/seo/og_image.html` with `node tool/seo/render_og_image.cjs`.

### After deploying (owner steps)

1. Google Search Console: add the domain property `uvilo.in` (verify with the
   DNS TXT record at Hostinger), submit `https://uvilo.in/sitemap.xml`, and
   use URL Inspection on `/`, `/about` and `/privacy` to request indexing.
2. Bing Webmaster Tools: import the site from Search Console.
3. Check link previews with the Facebook Sharing Debugger and the LinkedIn
   Post Inspector (WhatsApp uses the same tags).
4. Check the structured data with Google's Rich Results Test.
