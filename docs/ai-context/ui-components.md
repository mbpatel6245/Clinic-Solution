# Reusable components

## Tokens (`lib/core/design/app_theme.dart`)

`AppColors`, `AppSpacing`, `AppRadius`, `AppFontSize`, `AppBreakpoints`. `test/design/design_tokens_test.dart` fails when a screen uses a raw font size, corner radius or colour. `AppTheme.forLocale` picks fonts for Indian scripts. `UviloTheme` is an alias of `AppTheme`; do not extend it.

## Page building blocks (`lib/ui/widgets/app_design.dart`)

| Widget | Use for |
| --- | --- |
| `AppPage` | Scrolling page body with standard padding and maximum width |
| `AppPageHeading` | Title, introduction and actions |
| `AppSection` | White panel with optional title and trailing action |
| `AppStatusPill` | Status label with an `AppStatusTone` |
| `AppDetail` | Label and value pair |
| `AppMetricCard`, `AppMetricGrid` | KPI tiles, two per row on phones |
| `ResponsiveGrid` | Equal cards that wrap by width |
| `WorkspaceTabs` | Scrollable tabs inside a page |
| `AppHeading` | Marks a title as a heading for screen readers (1 page, 2 section) |
| `LabelledField` | Names an input or switch whose label is separate text |
| `AppPickerField` | A field that opens a date, time or patient picker |
| `AppSpinner`, `AppLoadingBar` | Loading indicators that are announced |

Usual page: `AppPage` > `Column` > `AppPageHeading`, then `AppSection`s.

## Other shared widgets

| Widget | File | Use for |
| --- | --- | --- |
| `ReviewFlowPage`, `ReviewBanner`, `ReviewCard`, `ReviewField` | `lib/ui/widgets/review_flow.dart` | Review, approve or confirm screens |
| `AuthLayout`, `AuthTextField`, `AuthButton` | `lib/ui/widgets/auth_layout.dart` | Sign-in, register, recovery |
| `AppNotificationsControl` | `lib/ui/widgets/app_notifications_control.dart` | Push notification setting |
| `PushPromptBanner` | `lib/ui/widgets/push_prompt_banner.dart` | Offer to turn on push, above the workspace |
| `AdaptiveWorkspace`, `AdaptiveContent` | `lib/shared/presentation/adaptive_workspace.dart` | App shell; main content with a side column |
| `GuardedDialogContent` | `lib/shared/presentation/guarded_dialog_content.dart` | Dialogs that must close off when access changes |
| `ClinicLogo`, `OrbytezaByline` | `lib/core/design/clinic_brand.dart` | Branding |
| `ClinicalCard`, `ClinicalPatientBanner`, `ClinicalAllergyBanner` | `lib/features/clinical/presentation/clinical_components.dart` | Clinical screens |
| `ModuleSwitchList` | `enterprise_screens.dart` | Module on/off lists |

## Layout sizes

- `AppBreakpoints`: compact below 600, medium 960, expanded 1200.
- `AdaptiveWorkspace`: bottom bar and drawer on phones, rail on tablets, sidebar on wide windows.
- Use `AdaptiveTheme.isCompact(context)` for phone density. Do not check the platform.

## Avoid in new screens

`CommonText`, `CommonButton`, `CommonTextField`, `CommonDropdown`, `CommonRadioGroup` and `AppTextStyles` are older parts that few files use. Prefer Material controls styled by `AppTheme`.
