# Phone and tablet layout

The app follows the Material 3 window size classes. Desktop keeps the Figma design.

| Window | Width | Navigation | Spacing |
| --- | --- | --- | --- |
| Phone (compact) | under 600 dp | 56 dp top bar with one action and a More options menu, bottom navigation bar (4 + More), Figma drawer | 16 dp page and panel padding, 22 dp page titles, two-up metric tiles |
| Tablet (medium) | 600 to 999 dp | Labelled navigation rail with the Uvilo mark; scrolls when a role has many pages | Figma sizes |
| Desktop (expanded) | 1000 dp and up | Figma sidebar | Figma sizes |

Shared pieces live in `lib/core/design/app_theme.dart` (`AppTheme.compact`, `AdaptiveTheme`),
`lib/ui/widgets/app_design.dart` (`appPageTitleSize`, `appPanelPadding`, `AppMetricGrid`) and
`lib/shared/presentation/adaptive_workspace.dart`. Touch targets stay at 48 dp.

Render every review screen at phone or tablet size:

```
flutter test test/visual --dart-define=FIGMA_REVIEW=true --dart-define=REVIEW_DEVICE=phone   # or tablet
flutter test test/visual/mobile_shell_review_test.dart --dart-define=FIGMA_REVIEW=true
```

Images land in `build/figma-review/<device>/`. Before and after comparisons are in `screenshots/`.
