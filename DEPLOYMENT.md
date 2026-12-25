# Automatic deployments

The website is moving from HostGator to Firebase Hosting. Each deploy goes to
both until the DNS of `uvilo.in` is switched, and only to Firebase after that.
See [docs/release/firebase-hosting.md](docs/release/firebase-hosting.md). The
HostGator steps below apply until the switch.

Every push to `main` builds the Flutter web application and deploys the
contents of `build/web` to the cPanel document root for
`https://uvilo.in`. `www.uvilo.in`, `uvilo.fit` and older addresses redirect
there (see `docs/release/domain-uvilo.md`).

The workflow uses a dedicated SSH key. Do not add the cPanel password or a
private key to this repository.

## One-time setup

1. In cPanel, open **Security > SSH Access > Manage SSH Keys > Generate a New
   Key**. Create a dedicated deployment key named `github_clinic_deploy`, use
   RSA with a 4096-bit size, and protect it with a strong passphrase.

2. Under **Public Keys**, select **Manage > Authorize** for the new key. Under
   **Private Keys**, select **View/Download** and copy the OpenSSH/PEM private
   key, including its BEGIN and END lines. Do not use a PuTTY `.ppk` value.

3. In the GitHub repository, open **Settings > Secrets and variables > Actions**
   and create these repository secrets:

   - `CPANEL_SSH_PRIVATE_KEY`: the complete downloaded private key.
   - `CPANEL_SSH_KEY_PASSPHRASE`: the passphrase used when generating the key.
   - `CPANEL_SSH_KNOWN_HOSTS`: the verified output of:

     ```powershell
     ssh-keyscan -p 22 sh016.hostgator.in
     ```

   The workflow loads the encrypted key into a temporary SSH agent. Secret
   values are not written to the repository.

4. Push to `main` or open **Actions > Deploy clinic web app > Run workflow**.
   Follow the run until the deployment and production verification both pass.

## Deployment target

- Host: `sh016.hostgator.in`
- SSH port: `22`
- User: `mobituvx`
- Domain: `uvilo.in` (aliases redirect via `web/.htaccess`)
- Server directory: detected over SFTP by matching the deployed production
  JavaScript bundle, then restricted to known locations inside the account
  home directory.

The deploy step uploads the generated site recursively over SFTP. It does not
require cPanel shell access and does not alter the server's `.well-known`
directory or `.ftpquota` file.
The workflow publishes `deployment.txt` containing the deployed commit SHA and
reads it back through the production domain, so updating an unrelated server
directory can no longer report a successful deployment.

## Android Firebase App Distribution

Every push to `main` also builds a release APK, runs the Flutter tests, and
uploads the APK to Firebase App Distribution. Complete this one-time setup:

1. In Google Cloud IAM, create a dedicated service account for GitHub Actions.
2. Grant it the **Firebase App Distribution Admin** role for the Firebase
   project, then download a JSON key.
3. Add the complete JSON document as the GitHub Actions repository secret
   `FIREBASE_SERVICE_ACCOUNT_JSON`.
4. In Firebase App Distribution, create a tester group. Add its alias to the
   optional GitHub Actions repository variable `FIREBASE_TESTER_GROUPS`.
   Multiple aliases can be comma-separated. If this variable is omitted, the
   release is uploaded but no group is notified automatically.

The workflow uses Firebase Android app ID
`1:715512178126:android:d5c3e4baacad954482779f`. The generated APK is also kept
as a private GitHub Actions artifact for 14 days.

## Cross-platform verification

Pull requests run the Flutter tests, the access-rule and server tests, and the
web, Android, Windows and Linux builds (`cross-platform-ci.yml`). macOS and iOS
build each night, on changes to the Apple projects or packages, and by hand
(`apple-build.yml`), because GitHub is often short of Macs.

Linux has no Firebase plugins, so the app talks to Firestore and Auth over REST
there. It is a complete app, with an encrypted offline copy.

Firestore's offline cache is on for Android, iOS, macOS and web. Windows has no
saved Firestore data and needs a connection.

## Desktop downloads, stores and the server

- **Desktop apps** on the homepage come from **Publish app downloads**
  (`publish-apps.yml`). See `WEB_HOMEPAGE.md`.
- **Google Play** bundle: run **Android store bundle**
  (`store-release-android.yml`). See `docs/store/README.md`.
- **Cloud Functions, Firestore rules and indexes** are not deployed by GitHub.
  Run the commands in `docs/release/deploy-checklist.md`.

## If the website deploy fails

HostGator does not answer some GitHub machines. `upload-web.yml` tries up to
four; if it still fails, press **Re-run failed jobs**.
`https://uvilo.in/deployment.txt` shows the commit that is live.

## Rollback

Revert the problematic commit on `main`, or select an older commit and run the
workflow manually after temporarily creating a branch from that commit. A new
successful deployment replaces the generated production files with that build.

## Domain

The app lives at `https://uvilo.in`. See `docs/release/domain-uvilo.md` for
the DNS, cPanel, SSL and email set-up and the old addresses that redirect.
