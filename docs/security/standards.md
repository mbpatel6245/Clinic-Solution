# Security standards

Uvilo is checked against two OWASP standards. Last self-check: 24 December
2026, by reading the code. **This is not a certification**: that needs an
independent auditor (and, for ISO 27001 or SOC 2, an audited organisation).

| App | Standard |
| --- | --- |
| Website, web app, Cloud Functions, Firestore rules | OWASP ASVS 5.0, target level 2 |
| Android, iOS | OWASP MASVS 2 |
| Windows, macOS, Linux | OWASP has no desktop standard, so the parts of both that apply |

Uvilo does not fully meet level 2 yet. The open gaps are below.

## Meets the standard

| Area | How |
| --- | --- |
| Access control (ASVS V8) | `firestore.rules` and the callables check sign-in, role and clinic on the server (rules read in full, callables sampled; emulator tests run in CI) |
| Input checks (V2) | Callables validate fields and lengths; public booking is rate limited |
| Tokens and passwords (V6, V7) | Firebase Authentication; password asked again before sensitive account actions; "sign out on all devices" |
| Connections (V12, MASVS-NETWORK) | HTTPS only. Certificates are not pinned |
| Secrets (V13) | Firebase secrets and GitHub secrets. A pattern search of the git history on 24 December 2026 found none |
| Webhooks | Razorpay and Twilio signatures checked; MSG91 uses a shared secret |
| Server packages (V15) | `npm audit` runs on every pull request |
| Data on the phone (MASVS-STORAGE) | Android backups are off; data sits in the app's private storage |
| Data on Linux | Offline copy encrypted with AES-256, key in the system keyring |
| macOS | App sandbox on |
| New passwords (V6.2) | One rule everywhere, `PasswordRule`: 8 or more characters, common passwords refused, no forced mix. The app applies it; Firebase itself only asks for 6 until the project uses Identity Platform |
| Data after sign-out (V14.3.1, MASVS-STORAGE) | The offline copy is erased at sign-out. See the exceptions below |
| Unattended computer (V7.3.1) | Web and desktop lock after 30 minutes and ask for the password. See below |
| App switcher (MASVS-PLATFORM) | iPhone and Android 13 and newer show a blank preview |
| Logs (V16.2.5) | Log lines hold no email addresses or stock details |
| Data that is no longer needed (V14.2) | A deleted clinic is erased by itself after 85 days (`eraseDepartedClinicsNightly`), unless the owner keeps its records |
| Change log (V16.3) | Every change to a clinical record is saved in one step with its entry in `audit_logs`: who, what, when. Entries cannot be edited or deleted by the apps |
| Package updates (V15.2.1) | Dependabot proposes updates monthly for Flutter, server and GitHub Actions packages |

## Sign-out and the idle lock

- **Unsent work is never erased.** If changes are still waiting when someone
  signs out, or their session ended by itself, the offline copy stays until
  that person signs in and out again on that device. They are told so.
  On Linux only the waiting changes stay, encrypted.
- **The lock covers the page instead of signing out**, so a half-written note
  is still there after unlocking. The app does this, not the server: it stops
  a passer-by, not someone who can open the browser's developer tools.
- Unlocking needs internet, except for the person who signed in since the app
  was opened (a salted hash is kept in memory for that, five tries).
- The waiting-room token screen does not lock while it is shown.
- Phones and tablets rely on the device's own lock.

## Browser protections (`web/.htaccess` and `firebase.hosting.json`)

HostGator reads the first file and Firebase Hosting the second. Change both
together; `tool/ci/check_site.cjs` fails if their policies differ.

`Content-Security-Policy` lists every outside service the site may use. **When
you add a web service, or upgrade `printing` (its pdf.js version is in the
list), update that line and test the page**, or the browser blocks it.

- `unsafe-inline` and `unsafe-eval` stay because FlutterFire's loader and the
  `printing` package need them. The list of allowed hosts still applies.
- `Strict-Transport-Security` does not cover subdomains. Level 2 asks for
  `includeSubDomains`; first confirm every `uvilo.in` subdomain has HTTPS.
- To undo the policy quickly, remove the one `Content-Security-Policy` line.

## Open gaps

| Gap | Requirement | Fix |
| --- | --- | --- |
| No two-step sign-in | V6.3.3 (level 2) | Needs the Firebase upgrade to Identity Platform |
| App switcher preview on Android 12 and older | MASVS-PLATFORM-3 | Android offers no way to hide only the preview; blocking screenshots altogether would do it |
| Flutter packages get update proposals but no scan for known problems | V15.2.1, MASVS-CODE-3 | Turn on Dependabot alerts in the GitHub settings |
| No log of who only *viewed* a record. Google's Data Access logs are off unless turned on in Google Cloud | V16.3, DPDP Rules 2025 rule 6 (from May 2027) | Turn on Data Access logs for Firestore, or log each opening of a record |
| Logs are promised to go after one year in the privacy policy, but that is done by hand | V14.2 | A scheduled function |
| macOS app is not signed by Apple; Windows app is not signed | MASVS-RESILIENCE-2 | Needs the Apple account and a Windows certificate |

Not checked: the live server's TLS settings, installed apps on real devices,
and a penetration test by an outside party.
