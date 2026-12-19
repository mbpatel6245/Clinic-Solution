# Publishing Uvilo on the App Store and Google Play

Everything needed for a first submission. The listing text, privacy answers
and review notes are in [app-store.md](app-store.md) and
[google-play.md](google-play.md); the images are in `assets/` and
`screenshots/`.

## What is ready in the code

| Store rule | Where it is handled |
| --- | --- |
| Account deletion inside the app (Apple 5.1.1(v), Play User Data policy) | My profile > Sign-in and security > Delete my account |
| Deletion web link without the app (Play) | `https://clinic.orbyteza.com/delete-account` |
| Privacy policy reachable in the app and on the web | `/privacy`, linked on sign-in, account and every legal page |
| No digital purchases outside store billing (Apple 3.1.1, Play Payments) | Android, iOS and macOS builds show the plan, usage and past payments but no plan prices, buttons or sales links (`lib/core/platform/store_policy.dart`). Clinics buy plans on the web. Patient bills stay payable because they pay for care given in person (Apple 3.1.5(a), allowed by Play). |
| Privacy manifest (Apple) | `ios/Runner/PrivacyInfo.xcprivacy`: no tracking, data used only for app functionality |
| Export compliance (Apple) | `ITSAppUsesNonExemptEncryption = false` in `Info.plist`: HTTPS and on-device data protection only, in an app whose purpose is not security |
| Target API level (Play: Android 16 / API 36 for new apps) | Flutter 3.47 targets API 36; min API 24 |
| SDK (Apple: Xcode 26 / iOS 26 SDK since 28 April 2026) | Build on a Mac with Xcode 26 or later |
| No patient data in phone backups | Android cloud backup and device transfer are off (`data_extraction_rules.xml`) |
| Icons | Regenerated from the Uvilo mark: iOS set (opaque 1024), Android adaptive + themed (monochrome) + legacy, Play 512 icon. `python3 tool/store/generate_store_icons.py` |
| Screenshots | Real screens with fictional sample data at each store's exact size. See below. |
| AI features | Off by default (`CLINIC_AI_ENABLED`). Keep them off for the first submission: AI suggestions in a medical app draw extra review under Apple 1.4.1. |

## Images

| File | Use |
| --- | --- |
| `assets/app-store-icon-1024.png` | App Store icon (Xcode also takes it from the asset catalogue) |
| `assets/play-store-icon-512.png` | Play Console > Store listing > App icon |
| `assets/play-feature-graphic-1024x500.png` | Play Console > Store listing > Feature graphic |
| `screenshots/iphone-6.9/` (1320 x 2868) | App Store: iPhone 6.9" display. Apple scales these down for smaller iPhones. |
| `screenshots/ipad-13/` (2064 x 2752) | App Store: iPad 13" display (required because the app runs on iPad) |
| `screenshots/android-phone/` (1080 x 1920) | Play: Phone screenshots |
| `screenshots/android-tablet-7/` (1200 x 1920) | Play: 7-inch tablet screenshots |
| `screenshots/android-tablet-10/` (1600 x 2560) | Play: 10-inch tablet screenshots |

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

Update the privacy answers in both stores and `PrivacyInfo.xcprivacy` when
the app starts collecting something new. In particular:

- **Push notifications:** add the `aps-environment` entitlement, ask for
  permission only when it's useful, and on Android 13+ request
  `POST_NOTIFICATIONS`. Update Data safety ("Device or other IDs" for the
  push token).
- **Video consults:** camera and microphone usage strings in `Info.plist`
  (`NSCameraUsageDescription`, `NSMicrophoneUsageDescription`), and the
  matching Play permissions declaration.
- **AI suggestions:** say in the listing and in the app that they are drafts
  a doctor reviews, and update Apple's age rating answers.
- **Selling plans in the app:** only through Apple In-App Purchase and Google
  Play Billing.
