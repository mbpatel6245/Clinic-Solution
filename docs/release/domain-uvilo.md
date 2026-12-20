# Move Uvilo to uvilo.in

Goal: `https://uvilo.in` is the one public address of the web app and the
homepage. These all send visitors there permanently (301), keeping the path,
so old QR posters, bookmarks and email links keep working:

- `www.uvilo.in`
- `uvilo.fit` and `www.uvilo.fit` (brand protection)
- `clinic.orbyteza.com` (current address)
- `clinic.mobitab.co.in` (older address)

The app stays on the same HostGator account and folder. Only the address
changes. The redirects live in `web/.htaccess`.

**No rush, nothing breaks meanwhile.** Each deploy first checks whether
`https://uvilo.in` already serves the app (`tool/ci/live_domain.sh`). Until
it does, deploys keep going to `clinic.orbyteza.com` and leave the uvilo.in
redirects out, so the current site keeps working and updating. The first
deploy after steps 1 to 4 are done switches everything to uvilo.in. To
switch right away, run **Actions > Deploy clinic web app > Run workflow**.

## 1. Find the HostGator website IP

In Hostinger hPanel open **Domains > orbyteza.com > DNS / Nameservers** and
copy the value of the `A` record named `clinic`. That is the HostGator IP that
already serves the app. (HostGator cPanel shows the same value as
**Shared IP Address** in the right-hand column.)

## 2. DNS at Hostinger (uvilo.in and uvilo.fit)

For **each** of `uvilo.in` and `uvilo.fit`, in hPanel open
**Domains > (domain) > DNS / Nameservers > DNS records**. Keep the Hostinger
nameservers (`ns1.dns-parking.com`, `ns2.dns-parking.com`).

1. Delete the parking records Hostinger added: the `A` record for `@`, any
   `AAAA` record for `@` or `www`, and any `ALIAS`/`CNAME` for `@`.
2. Add:

   | Type  | Name | Points to             | TTL  |
   |-------|------|-----------------------|------|
   | A     | @    | HostGator IP (step 1) | 3600 |
   | CNAME | www  | the domain itself (`uvilo.in` / `uvilo.fit`) | 3600 |

   If a `www` CNAME already exists, edit it instead of adding a second one.
3. Leave MX, TXT and CAA records alone. If a `CAA` record exists, make sure
   it allows `letsencrypt.org` and `sectigo.com` (AutoSSL uses either).

DNS usually takes 15 minutes to a few hours. Check with
`nslookup uvilo.in` (Windows) until it returns the HostGator IP.

## 3. HostGator cPanel: attach the domains to the app folder

1. cPanel > **Domains** > **Create A New Domain**.
2. Domain: `uvilo.in`. Untick **Share document root**. Set **Document Root**
   to the folder that serves the app today (the folder shown next to
   `clinic.orbyteza.com` in the same Domains list). Submit.
3. Repeat for `uvilo.fit` with the **same** document root. It only ever
   redirects, so pointing it at the same folder is enough.
4. If cPanel says the plan's domain limit is reached, the hosting plan does
   not allow more add-on domains. Then use Hostinger's domain forwarding for
   `uvilo.fit` instead (hPanel > Domains > uvilo.fit > Redirect,
   301 to `https://uvilo.in`) and contact HostGator about `uvilo.in`.

## 4. SSL certificates

cPanel > **SSL/TLS Status** > tick `uvilo.in`, `www.uvilo.in`, `uvilo.fit`,
`www.uvilo.fit` > **Run AutoSSL**. Wait until each shows a green padlock.
Then open `https://uvilo.in`: the Uvilo homepage should load (the current
version, because nothing is deployed yet).

## 5. Run the deploy

Run **Actions > Deploy clinic web app > Run workflow**. Its log says
`Live address: uvilo.in (uvilo.in redirects: on)`. After it goes green:

- `https://uvilo.in/` opens Uvilo.
- `https://clinic.orbyteza.com/c/<page>` lands on `https://uvilo.in/c/<page>`.
- `http://uvilo.fit` and `https://www.uvilo.in` land on `https://uvilo.in/`.

## 6. Firebase

1. Firebase console > **Authentication > Settings > Authorized domains** >
   **Add domain**: `uvilo.in`. Keep `clinic.orbyteza.com` for a few weeks,
   then remove it.
2. Cloud Functions address used in emails/SMS: in
   `functions/.env.clinical-solution-5dc1d` set
   `CLINIC_APP_URL=https://uvilo.in`, then deploy:
   `firebase deploy --only functions`. (Changing the default in code does not
   override a value already set in that file.)
3. Only if you created a reCAPTCHA / App Check site key for the web: add
   `uvilo.in` to that key's domains in Google Cloud > Security > reCAPTCHA.
4. API key: the browser key has API restrictions only, no website
   restriction, so nothing to change. If you ever add website restrictions,
   include `https://uvilo.in/*`.

## 7. Razorpay

The webhook goes to the Cloud Function
(`https://asia-south1-clinical-solution-5dc1d.cloudfunctions.net/razorpayWebhook`),
not to the website, so **webhooks need no change**.

Update the website on file: Razorpay Dashboard > **Account & Settings >
Business website detail** > change to `https://uvilo.in`, with policy pages:

- Privacy: `https://uvilo.in/privacy`
- Terms: `https://uvilo.in/terms`
- Refunds: `https://uvilo.in/refunds`
- Contact: `https://uvilo.in/contact`

Razorpay may re-check the website. Payments keep working on the old details
while it does. Raise a support ticket if the field is locked.

## 8. Email (optional, later)

Emails keep sending from `no-reply@clinic.orbyteza.com`, which MSG91 has
already verified. Their links now point at uvilo.in. To send from
`no-reply@uvilo.in` later: add `uvilo.in` in MSG91 > Email > Domains, add the
SPF/DKIM/CNAME/MX records it shows in Hostinger DNS for uvilo.in, then set
`MSG91_EMAIL_DOMAIN=uvilo.in` and `MSG91_EMAIL_FROM=no-reply@uvilo.in` and
deploy functions. Support addresses stay `support@orbyteza.com` and
`inquiry@orbyteza.com`.

## 9. Elsewhere

Update the address in Google Search Console (add `uvilo.in` as a property),
the Play Store / App Store listings (website and privacy URL), Firebase App
Distribution notes, social profiles and any printed material.
