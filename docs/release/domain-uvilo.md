# uvilo.in

`https://uvilo.in` is Uvilo's only public address: website, web app, public
clinic pages, QR posters, email links and email sender.

The website is being moved to Firebase Hosting: see
[firebase-hosting.md](firebase-hosting.md). Until the DNS is switched, the
set-up below applies.

## How it is set up (December 2026)

- **DNS (Hostinger):** `uvilo.in` and `uvilo.fit` have an `A` record for `@`
  pointing at the HostGator server (`162.241.123.123`) and a `www` CNAME to
  the domain itself.
- **HostGator cPanel:** `uvilo.in` and `uvilo.fit` are domains whose document
  root is the app folder `/home2/mobituvx/clinic`. cPanel also made the helper
  hosts `uviloin.mobitab.co.in` and `uvilofit.mobitab.co.in`.
- **SSL:** HostGator AutoSSL issues and renews the certificates by itself.
- **Firebase Authentication:** `uvilo.in` is an authorized domain.
- **Deploys:** `.github/workflows/deploy-web.yml` and `publish-apps.yml`
  upload to the folder that serves `https://uvilo.in`.
  HostGator does not answer some of GitHub's machines. The web deploy then
  moves to another machine by itself, up to four (`upload-web.yml`). If
  `publish-apps.yml` times out on `uvilo.in`, press **Re-run failed jobs**.

## Redirects

`web/.htaccess` sends these to `https://uvilo.in` permanently (301), keeping
the path, so printed QR posters and links sent before the move still work:

- `www.uvilo.in`, `uvilo.fit`, `www.uvilo.fit`
- the retired addresses `clinic.orbyteza.com` and `clinic.mobitab.co.in`
- the cPanel helper hosts above

A retired address only redirects while its DNS still points at HostGator.
Delete its DNS record once nothing printed or sent still uses it; the app
itself never links to it.

## Email

Account and notification emails are sent through MSG91 from
`no-reply@uvilo.in`. The `uvilo.in` DNS zone holds the MSG91 records (SPF,
DKIM, CNAMEs, MX `mx1.mailer91.com` 5 / `mx2.mailer91.com` 10) and DMARC.
On 25 December 2026 a public lookup of `uvilo.in` found DMARC but no MX or SPF
record: check them in Hostinger and MSG91.
In `functions/.env.clinical-solution-5dc1d`:

```
CLINIC_APP_URL=https://uvilo.in
MSG91_EMAIL_DOMAIN=uvilo.in
MSG91_EMAIL_FROM=no-reply@uvilo.in
```

then `firebase deploy --only functions`. Product support is
`support@uvilo.in` (app, emails, store listings); `inquiry@orbyteza.com` stays
the company address for sales and privacy or grievance requests.

## Razorpay

The webhook calls the Cloud Function, not the website, so it needs no
change. The business website on file is `https://uvilo.in`, with
`/privacy`, `/terms`, `/refunds` and `/contact`.

## Store listings

Use `https://uvilo.in/` (website), `/privacy` (privacy policy), `/contact`
(support) and `/delete-account` (Google Play deletion link).
