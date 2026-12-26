# Uvilo (clinic_solution)

Multi-clinic management app. Flutter 3.47.0 client for web, Android, iOS, macOS, Windows and Linux; Firebase backend (Auth, Firestore, Cloud Functions on Node 22 and TypeScript, region `asia-south1`). Main packages: provider, go_router, drift.

This file is the map. Trust it instead of re-exploring the repo, and correct it in the same PR when your change makes a line wrong. If code and a doc disagree, the code wins.

## Find code cheaply

1. Start from the map below, then `git grep -n "<symbol>" -- <folder>`. Search one folder, not the repo root.
2. List a large file's symbols before opening it: `grep -nE "^(class|enum|extension)|^  (Future|Stream|static)" <file>` for Dart, `grep -nE "^export|^(async )?function" <file>` for TypeScript.
3. Read only the range around the symbol. Read a whole file only if it is under about 300 lines or you are changing most of it.
4. Before changing a shared symbol, grep its callers, including `test/`.
5. Do not re-read files or re-run searches already done in this session.

**Never open or grep without a path filter** (generated or huge):
- `lib/l10n/catalog/label_catalog.g.dart` (3.2 MB), `lib/l10n/generated/`, `lib/generated/`, `fontlocale/`
- `lib/l10n/catalog/*.json` (150 to 300 KB each): grep for the key
- `pubspec.lock`, `functions/package-lock.json`, `functions/lib/` (build output), `build/`

**Read by range only:** `enterprise_screens.dart` (3,050 lines), `payment_widgets.dart` (2,090), `firestore_services.dart` (1,910), `home_screen.dart` (1,180), `functions/src/index.ts` (835), `firestore.rules` (750; grep `match /<collection>`).

## Map

| Need | Look in |
| --- | --- |
| Startup, providers | `lib/main.dart` |
| Routes, page titles | `lib/ui/navigation/` |
| Signed-in shell, tabs by role | `lib/ui/views/home/home_screen.dart` |
| Roles, permissions, modules | `lib/core/auth/app_role.dart`, `lib/services/session_controller.dart` |
| A feature | `lib/features/<name>/{data,domain,presentation}` (not every feature has all three) |
| Other clinic screens | `lib/ui/views/home/` |
| Setup, reception, billing, vaccination, reminders, reports, data exchange | `lib/ui/views/home/enterprise/enterprise_screens.dart` |
| Shared Firestore reads and writes | `FirebaseFireStore` in `lib/services/firestore_services.dart` |
| Shared models | `lib/data/datasources/` |
| Database and auth interfaces | `lib/core/store/store.dart`, `lib/core/auth/clinic_auth.dart` |
| Sign-out, idle lock, password rule | `lib/services/end_session.dart`, `lib/ui/widgets/idle_lock.dart`, `lib/core/auth/password_rule.dart` |
| Theme tokens, shared widgets | `lib/core/design/app_theme.dart`, `lib/ui/widgets/app_design.dart`, `lib/ui/widgets/review_flow.dart` |
| Cloud Functions | `functions/src/<topic>.ts`, exported from `functions/src/index.ts` |
| Access rules, indexes | `firestore.rules`, `firestore.indexes.json` |
| How people use the app, by role | `docs/app-flows/README.md` |
| How the parts work together | `docs/ai-context/` (start with `architecture.md`, open only the file you need) |
| Website hosting, redirects, headers | `firebase.hosting.json`, `web/.htaccess`, `docs/release/firebase-hosting.md` |
| Deploy and setup steps | `docs/release/deploy-checklist.md` (grep `^## `, read one section) |

## Architecture rules

- **No Firebase SDK in screens or features.** Use `ClinicStore` and `ClinicAuth`. Linux has no Firebase plugins and runs on the REST versions, so a direct `cloud_firestore` or `firebase_auth` import breaks it. Check `AppBackend.isConfigured`, not `Firebase.apps`.
- **Clinic data lives under `clinics/{clinicId}/...`.** Never read or write across clinics. Firestore field names are snake_case.
- **Sensitive writes go through a callable.** Client: a repository in `data/` using `ScopedClinicCallable`, turning failures into plain messages. Server: `create<Topic>Handler(db)` wrapped by `onCall({region: "asia-south1"})`, which checks auth, action and clinic. `branches_repository.dart` with `branches.ts` is a short example to copy.
- Reuse the `operationId` pattern where a retry must not repeat a command.
- A new collection or client write needs a `firestore.rules` change and a rules test.
- Plan sales are hidden in store builds: keep the `lib/core/platform/store_policy.dart` checks.
- Store rules (see `docs/store/README.md`): a new AI request calls `ensureAiSharingConsent` first and shows `AiReportButton` beside its draft; a new Android permission goes in `docs/store/android-permissions.txt`; in-app text never names Android or Google Play.

## Conventions

- **Reuse first.** Grep `app_design.dart` and the feature's folder before writing a widget, helper or model.
- **Styling:** use `AppColors`, `AppSpacing`, `AppRadius`, `AppFontSize` and the theme, with no raw colours, radii or font sizes in screens. Style a control once in `AppTheme`, not per screen.
- **Accessibility (WCAG 2.2 AA):** titles in `AppHeading`, unlabelled inputs in `LabelledField`, date/time/patient pickers as `AppPickerField`, loading as `AppSpinner` or `AppLoadingBar`, icon buttons with a `tooltip`. Use `labelText`, not only `hintText`. Call `expectAccessible` (`test/support/accessibility.dart`) in new screen tests.
- **Doctor names:** show them with `doctorTitle` (`lib/core/text/doctor_title.dart`) or a getter built on it (`doctorName`, `title`, `professionalName`). Save names as typed, without adding "Dr.".
- **Text:** no hardcoded user-facing strings. Use `context.tr('namespace', 'key')`. Add the key to `lib/l10n/catalog/en.json` (missing translations fall back to English), then run `dart run tool/gen_label_catalog.dart`. Files already using `AppLocalizations` take keys from `lib/l10n/intl_*.arb`, then `flutter gen-l10n`.
- **New public page:** also update `tool/seo/build_pages.cjs`, `page_titles.dart`, `web/.htaccess` and `firebase.hosting.json`.
- Run `dart format` only on files you changed.

## Working rules

- Change only what the task needs. No unrelated refactoring, renames, reformatting or dependency upgrades; mention them instead.
- **Plan first** (files, approach, tests, deploy steps) and get approval when a change touches `firestore.rules`, payments, auth or roles, stored data shape, the store/auth interfaces, or more than about five files. Small fixes need no plan.
- Never commit secrets: `key/`, `*.jks`, `key.properties`, `functions/.env*`.
- Merging to `main` deploys the website. Functions, rules and indexes are deployed by hand, so list any needed deploy in the PR and in `deploy-checklist.md`.

## Check your change

Run the narrowest check that covers it. CI runs the full suite on every PR.

```sh
flutter analyze lib/features/<name>
flutter test test/<name>                      # find tests: git grep -l "<Symbol>" -- test
flutter test test/design                      # after theme or shared widget changes
dart run tool/gen_label_catalog.dart --check  # after editing catalog JSON

# Functions (npm ci --prefix functions once)
npm run build --prefix functions && node --test functions/lib/<topic>.test.js

# Emulator and rules tests: build functions first; needs Java 21
npx --yes firebase-tools@14.18.0 emulators:exec --only firestore --project demo-clinic \
  --config firebase.rules-test.json "node --test functions/tests/<topic>.test.cjs"
# Rules tests are in functions/test/*_rules.test.mjs
```

After a failure, re-run only the failing test. Report what you ran and what you did not.
