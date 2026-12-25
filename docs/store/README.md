# Publishing Uvilo on the App Store and Google Play

Everything needed for a first submission. The listing text, privacy answers
and review notes are in [app-store.md](app-store.md) and
[google-play.md](google-play.md); the images are in `assets/` and
`screenshots/`.

## What is ready in the code

Checked against the App Review Guidelines and Google Play policies on
25 December 2026, on the app as it is on `main` (video consults, app
notifications, AI drafts, AI credits and paid video consults included).

| Store rule | Where it is handled |
| --- | --- |
| Account deletion inside the app (Apple 5.1.1(v), Play User Data policy) | My profile > Sign-in and security > Delete my account |
| Deletion web link without the app (Play) | `https://uvilo.in/delete-account` |
| Privacy policy reachable in the app and on the web | `/privacy`, linked on sign-in, account and every legal page. It names every service provider: Google Cloud and Firebase, Firebase Cloud Messaging, 100ms (video), Razorpay, MSG91 and Google Vertex AI. |
| No digital purchases outside store billing (Apple 3.1.1, Play Payments) | Android, iOS and macOS builds show the plan, usage, AI credits and past payments but no plan prices, top-up packs, buttons or sales links (`lib/core/platform/store_policy.dart`). Clinics buy plans and credits on the web. |
| Payments that are allowed outside store billing | Patient bills for in-person care (Apple 3.1.5(a)) and paid video consultations, a live one-to-one service between a doctor and a patient (Apple 3.1.3(d); Play treats them as a real-world service). Both go through Razorpay. |
| Personal data sent to a third-party AI (Apple 5.1.2(i)) | Before the first AI draft each person sees what goes to Google Vertex AI and must tap **Allow and continue** (`lib/features/ai/ai_sharing_consent.dart`). |
| Flagging AI output in the app (Play AI-generated content policy) | **Report AI output** beside every AI draft (lab scan, pasted lab text, decision support). Reports go to `ai_output_reports` for the owner to review. Deploy `functions:reportAiOutput` (deploy-checklist section 24). |
| Naming other platforms (Apple 2.3.10) | Text inside the app no longer names Android or Google Play. On iPhone and iPad the QR poster names only the App Store. |
| Permissions explained before use | Camera and microphone: asked only when a video call starts, with `Info.plist` reasons. Notifications: the system prompt appears only after the person taps **Turn on** under App notifications (account page or patient reminders), never at launch. |
| Android permissions match the listing | CI fails if the release APK asks for a permission not in `docs/store/android-permissions.txt` (`tool/store/check_android_permissions.sh`). |
| Privacy manifest (Apple) | `ios/Runner/PrivacyInfo.xcprivacy`: no tracking; name, email, phone, address, health records, purchases, user ID, messages, support requests and the notification device ID for app functionality; crash data, pages opened and coarse location for analytics, not linked to the person |
| Export compliance (Apple) | `ITSAppUsesNonExemptEncryption = false` in `Info.plist`: HTTPS and on-device data protection only, in an app whose purpose is not security |
| Target API level (Play: Android 16 / API 36 since 31 August 2026) | Flutter 3.47 targets API 36; min API 24 |
| SDK (Apple: Xcode 26 / iOS 26 SDK since 28 April 2026) | Build on a Mac with Xcode 26 or later; minimum iOS 16 |
| No patient data in phone backups | Android cloud backup and device transfer are off (`data_extraction_rules.xml`) |
| Icons | Generated from the Uvilo mark: iOS set (opaque 1024), Android adaptive + themed (monochrome) + legacy, Play 512 icon. `python3 tool/store/generate_store_icons.py` |
| Screenshots | Real screens with fictional sample data at each store's exact size. See below. |

## Images

| File | Use |
| --- | --- |
| `assets/app-store-icon-1024.png` | App Store icon (Xcode also takes it from the asset catalogue) |
| `assets/play-store-icon-512.png` | Play Console > Store listing > App icon |
| `assets/play-feature-graphic-1024x500.png` | Play Console > Store listing > Feature graphic |
| `screenshots/iphone-6.9/` (1320 x 2868) | App Store: iPhone 6.9" display. Apple scales these down for smaller iPhones. |
| `screenshots/ipad-13/` (2064 x 2752) | App Store: iPad 13" display (required because the app runs on iPad) |
| `screenshots/android-phone/` (1080 x 1920) | Play: Phone screenshots |
| `screenshots/android-tablet-7/` (1224 x 2176, 9:16) | Play: 7-inch tablet screenshots |
| `screenshots/android-tablet-10/` (2560 x 1440, 16:9 landscape) | Play: 10-inch tablet screenshots |

Upload them in file order: 01 My day, 02 Reception, 03 Consultation,
04 Patient record, 05 Patient appointments, 06 Patient bills, 07 Hindi.

Regenerate after UI changes:

```
flutter test test/visual/store_screenshots_test.dart --dart-define=STORE_SCREENSHOTS=true
python3 tool/store/frame_screenshots.py      # pip install pillow
```

## Steps only you can do

1. **Enrol as an organisation, not an individual.** Apple requires apps in
   regulated fields such as health to come from a legal entity (5.1.1(ix)).
   Use ORBYTEZA TECH LLP with its D-U-N-S number for both the Apple Developer
   Program and the Google Play Console. A Play organisation account also
   skips the "12 testers for 14 days" closed test that new personal accounts
   must run before production.
2. **Create the review demo clinic** described in the review notes of both
   files (a doctor login and a patient login with sample data). Reviewers
   reject apps they cannot sign in to (Apple 2.1, Play App access).
3. **Deploy the web app** from this branch so `/delete-account` is live
   before you paste that link into Play Console.
4. **Android:** add the upload key as repository secrets
   (`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
   `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`), run the **Android store
   bundle** workflow from the Actions tab, and upload the `.aab`. Turn on
   Play App Signing when asked.
5. **iOS:** on a Mac with Xcode 26+, `flutter build ipa --release`, then
   upload with Transporter or Xcode Organizer. Signing needs the Apple
   Distribution certificate and an App Store provisioning profile for
   `com.orbyteza.uvilo`.
6. Fill in the store forms with the answers in the two files, then submit.

## If something is added later

Update the privacy answers in both stores, `PrivacyInfo.xcprivacy`,
`android-permissions.txt` and the privacy policy when the app starts
collecting something new or uses a new service provider.

- **Selling plans or credits in the app:** only through Apple In-App
  Purchase and Google Play Billing.
- **Phone OTP sign-in (MSG91):** no store change; phone number is already
  declared.
- **Sign-in with Google or another provider:** Apple then also needs Sign in
  with Apple (4.8).
- **Recording video calls:** add "Audio" and "Videos" as stored (not only
  processed ephemerally) in Data safety and Apple's label, and say so in the
  privacy policy.
