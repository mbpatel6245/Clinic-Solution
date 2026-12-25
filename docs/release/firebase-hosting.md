# uvilo.in on Firebase Hosting

HostGator sometimes takes 15 to 23 seconds to answer, or does not answer at
all. This moves the website and web app to Firebase Hosting. The address, the
Firebase data and the email set-up stay the same.

Nothing changes for visitors until the DNS records in step 4 are changed.

## How it works

- `firebase.hosting.json` describes two sites in the project
  `clinical-solution-5dc1d`:
  - `uvilo-web`: the website and app. Its pages, redirects, browser protections
    and caching match `web/.htaccess`.
  - `uvilo-downloads`: the app installers. A Hosting release replaces the whole
    site, so the installers need their own. `uvilo.in/downloads/...` leads there.
- The project's default site (`clinical-solution-5dc1d.firebaseapp.com`) is not
  used, because Firebase sign-in pages live there and must not get our headers.
- It is a separate file from `firebase.json`, so a hand-run `firebase deploy`
  never uploads an old local build.
- `deploy-web.yml` and `publish-apps.yml` deploy to Firebase on each run, then
  to HostGator. Firebase's copy sends the header `X-Uvilo-Host: firebase`; once
  `https://uvilo.in` sends it, the HostGator jobs are skipped by themselves.
- `node tool/ci/check_site.cjs <address>` checks the pages, redirects and
  protections. It runs on each pull request and after each deploy.

## Moving uvilo.in

### 1. Let GitHub deploy

In Google Cloud > IAM, edit the service account that GitHub already uses (it
has the role **Firebase App Distribution Admin**) and add **Firebase Hosting
Admin**. Then run **Actions > Deploy clinic web app**. It creates both sites
the first time. Until this is done the workflow only shows a warning.

Open `https://uvilo-web.web.app` and try the website and a sign-in.

### 2. Protect email for support@uvilo.in

Looked up on 25 December 2026: `uvilo.in` has **no MX record**. Mail servers
then deliver to the `A` record, which is HostGator today and would be Firebase
after the switch, and Firebase takes no mail. So before the switch, find where
the `support@uvilo.in` mailbox lives and add its MX record in Hostinger:

- **HostGator cPanel:** `sh016.hostgator.in`, priority 0.
- **Google Workspace or another provider:** the MX record it shows.

Send a mail to `support@uvilo.in` from another account and see it arrive before
going on.

### 3. Prepare the domain (no visitor notices)

In Firebase console > Hosting > `uvilo-web` > **Add custom domain**:

1. `uvilo.in`. Choose **Advanced setup**, the one for a domain that is already
   live. Add the TXT records it shows in Hostinger. Do not change the `A`
   record yet. The certificate can take from a few hours up to a day.
2. `www.uvilo.in`, with **Redirect to an existing website** set to `uvilo.in`.
   Add its TXT records too.

A name can hold several TXT records: **add** new ones, never edit an existing one.

### 4. Switch

When the console asks for the final records, in Hostinger > `uvilo.in` > DNS:

| Record | Change |
| --- | --- |
| `A` for `@` (`162.241.123.123`) | Replace with the address the console shows |
| `AAAA` for `@` | Only what the console shows; delete any other |
| `CNAME` for `www` | Replace with what the console shows for `www.uvilo.in` |

Leave everything else: MX, DMARC, any MSG91 records, the Search Console TXT and the `hosting-site` TXT (it keeps the certificate renewing).

Then run **Deploy clinic web app** once more. Its **Firebase Hosting** job must
be green and the HostGator jobs skipped.

### 5. Keep on HostGator

`uvilo.fit`, `clinic.orbyteza.com` and `clinic.mobitab.co.in` still point at
HostGator, and its last `.htaccess` sends them on to `uvilo.in`. Printed QR
posters use them, so keep the hosting account and the app folder. To close the
account later, first add these names to `uvilo-web` as redirects.

### Going back

Put the old `A` and `CNAME` records back. HostGator still has the last release
from before the switch, and deploys return to it by themselves.

## Undo a release

Firebase console > Hosting > `uvilo-web` > release history > **Roll back**.

## Cost

[Firebase's prices](https://firebase.google.com/docs/hosting/usage-quotas-pricing)
in December 2026: 10 GB of downloads and 10 GB of storage a month free, then
$0.15 per GB downloaded and $0.026 per GB stored. A new visitor to the app
downloads up to about 15 MB (measured on a local build), mostly the offline
copy. Set the number of releases to keep under **Release storage settings**.
