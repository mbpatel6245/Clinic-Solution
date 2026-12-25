# State, navigation and lifecycle

## App-wide state

Created once in `lib/main.dart` with `provider`:

| Provider | Holds |
| --- | --- |
| `SessionController` | User, roles, active clinic, modules, suspended and expired states |
| `FirebaseFireStore` | Shared clinic reads and writes for the active clinic |
| `SyncStatusService` | `checking`, `synced`, `pending`, `offline` |
| `LocaleProvider` | Language, saved on the device |

Use `context.watch` or `select` in `build`, and `context.read` in callbacks.

## Feature state

Most features use a `StatefulWidget` with a repository, not a view model:

- Create the repository and its stream once as `late final` fields, never inside `build`. Example: `clinic_branches_section.dart`.
- Show the stream with `StreamBuilder`. Keep busy and message flags in the `State`.
- Check `mounted` after every `await`.
- A `ChangeNotifier` is used where several pages share state (`OwnerConsole`) or work continues in the background (`BookingSync`).
- `late final` fields do not follow a changed `clinicId`. Give the widget a `ValueKey` that includes the clinic id, as `_accessCard` in `navigation.dart` does.

## Session flow

1. `ClinicAuth.authStateChanges()` triggers `SessionController._loadUser`.
2. The last role, name and clinic saved for that user show the workspace at once. `isLoading` stays true only if nothing was saved.
3. Live listeners on `users/{uid}`, the active clinic and `platform_settings/modules` then correct it.
4. `selectClinic` only writes `active_clinic_id`. The listener applies the change, so do not set the clinic locally.

**Sign-out order** (`_logOut` in `home_screen.dart`, repeated for `/account-security` in `navigation.dart`): `SessionController.clear()`, clear saved credentials, unregister push, `ClinicAuth.signOut()`. Skipping `clear()` makes it look like an expired session.

## Routes

- `lib/ui/navigation/navigation.dart` defines one `GoRouter`. Signed-out users on private routes go to `/login`; signed-in users on `/login` or `/staff` go to `/home`.
- A signed-out-accessible route must be added to `isPublicRoute`. A private top-level route must be added to `_knownTopLevel`, or the login redirect is skipped.
- Every page is wrapped by `_page`, which sets the web title through `PageMetaScope`.
- Web opens the requested address; native apps start at `/login`, or at the guide `/tour` the first time a phone or tablet opens the app signed out (`initial_location.dart`, `lib/features/tutorial/`).

## Inside /home

Workspace pages are not routes. `HomeScreen` builds a list of `_WorkspaceDestination`, one per `AppFeature` the session allows, and `AdaptiveWorkspace` shows the navigation.

- `LazyWorkspacePages` builds a page on first visit and then keeps it alive. `initState` does not run again when the user returns to a tab.
- Changing user or clinic resets the selected tab and rebuilds all pages.
- `HomeScreen` handles these states before any page: expired session, loading, suspended account or clinic, wrong clinic, no access.

**To add a workspace page:** add the `AppFeature`, map it in `AppRole.features` and `moduleForFeature` (`app_role.dart`), add a destination in `home_screen.dart`, then give it a place for each role in `lib/ui/navigation/menu_order.dart`.

## Lifecycle

- Start-up: `ClinicBootstrap` connects the backend, then shows the app, or an error screen with retry.
- Linux stops polling while the window is hidden (`LinuxBackend`).
- Offline booking synchronizes again on resume (`durable_booking_workspace.dart`).
- A dialog can outlive a clinic change or sign-out. Wrap sensitive dialogs in `GuardedDialogContent`.
