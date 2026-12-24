# Security standards

Uvilo is checked against two OWASP standards. Last self-check: 24 December
2026, by reading the code. **This is not a certification**: that needs an
independent auditor (and, for ISO 27001 or SOC 2, an audited organisation).

| App | Standard |
| --- | --- |
| Website, web app, Cloud Functions, Firestore rules | OWASP ASVS 5.0, target level 2 |
| Android, iOS | OWASP MASVS 2 |
| Windows, macOS, Linux | OWASP has no desktop standard, so the parts of both that apply |

Uvilo does not fully meet level 1 or level 2 yet. The open gaps are below.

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

## Browser protections (`web/.htaccess`)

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
| New accounts accept 6-character passwords; reset asks for 8 with letters and numbers | V6.2.1, V6.2.4, V6.2.5 (level 1) | One rule everywhere: 8 or more characters, common passwords refused, no forced mix |
| Clinic data saved for offline use stays in the browser or phone after sign-out | V14.3.1 (level 1), MASVS-STORAGE-2 | Clear it at sign-out, once waiting changes are sent |
| No automatic sign-out on an unattended computer | V7.3.1 (level 2) | Sign out web and desktop after 30 minutes without use |
| No two-step sign-in | V6.3.3 (level 2) | Needs the Firebase upgrade to Identity Platform |
| iPhone app switcher shows the last screen; same on Android 12 and older | MASVS-PLATFORM-3 | Cover the screen when the app goes to the background |
| Some log lines hold an email address or stock details | V16.2.5 (level 2) | Remove them |
| Flutter packages are not scanned for known problems; build tools are not pinned | V15.2.1, MASVS-CODE-3 | Dependabot, fixed versions |
| macOS app is not signed by Apple; Windows app is not signed | MASVS-RESILIENCE-2 | Needs the Apple account and a Windows certificate |

Not checked: the live server's TLS settings, installed apps on real devices,
and a penetration test by an outside party.
