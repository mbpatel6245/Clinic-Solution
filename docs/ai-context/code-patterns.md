# Code and test patterns

`CLAUDE.md` holds the rules. This file shows the patterns behind them, with files to copy.

## Dart

- **Repository:** constructor takes `clinicId` plus optional `store` and `command`, which default to the live ones. This is the test seam. See `branches_repository.dart`, `reminder_rule_repository.dart`.
- **Widget:** accepts an optional `repository` for the same reason. See `clinic_branches_section.dart`.
- **Failure:** a small exception class holding a label key, not user text (`BranchFailure`). The screen translates it.
- **Model:** `fromMap(data, id)` with safe defaults for missing or old fields, and `toMap()` that omits server-owned fields. `ClinicProfile.toMap` leaves out `parent_clinic_id`, for example.
- **Enums stored in Firestore:** `fromValue` accepts old spellings; write `storageValue`. See `AppRole`, `ClinicModule`.
- **Labels:** some features wrap their namespace in a helper (`PatientLabels`, `ClinicalLabels`, `DeskLabels`, `RevampLabels`). Use the helper already present in the file.
- **Platform code:** split into `_io` and `_web` files behind one import, as in `page_meta.dart` and `razorpay_checkout.dart`.
- **Imports:** both relative and `package:clinic_solution/` styles exist. Follow the file you are editing.

## TypeScript

- ES modules, strict mode: local imports end in `.js`.
- **Handler factory:** `create<Topic>Handler(db, ...)` takes its dependencies, such as the clock or Razorpay API, so tests can replace them. The exported `onCall` only wires them.
- **Pure rules** (limits, prices, times) are separate exported functions with unit tests, such as `planLimit` and `locationStatus`.
- **Usage month** is always `usageMonth(date)`, a UTC `yyyymm` number.
- **Secrets** come from `defineSecret`; settings from `defineString` or environment values. Features stay off until configured.

## Tests

| Testing | Where | Copy from |
| --- | --- | --- |
| Screen or repository | `test/<feature>/` | `test/branches/clinic_branches_section_test.dart` |
| Pure server function | `functions/src/<topic>.test.ts` | `branches.test.ts` |
| Server command with Firestore | `functions/tests/<topic>.test.cjs` | `branches.test.cjs` |
| Security rules | `functions/test/*_rules.test.mjs` | `branches_rules.test.mjs` |
| Screenshots for review | `test/visual/`, with `--dart-define=FIGMA_REVIEW=true` | `visual_harness.dart` |

- Widget tests must not reach Firebase: pass a fake `ClinicStore` (`implements ClinicStore` with `noSuchMethod`) and a fake command.
- A new emulator test file must also be added to a step in `.github/workflows/cross-platform-ci.yml`, or CI does not run it.
