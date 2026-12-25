#!/usr/bin/env bash
# Fails when a release APK asks for an Android permission that the store
# listing does not cover. Play reviews permissions (camera, microphone,
# foreground services, advertising ID) against the Data safety form and the
# permissions declarations, so a plugin update must not add one silently.
#
#   tool/store/check_android_permissions.sh build/app/outputs/flutter-apk/app-release.apk
#
# When a new permission is intended: add it to docs/store/android-permissions.txt
# and update docs/store/google-play.md (and Play Console) in the same change.
set -euo pipefail
apk="${1:?usage: $0 path/to/app-release.apk}"
allowed="$(dirname "$0")/../../docs/store/android-permissions.txt"
aapt2="$(ls -d "${ANDROID_HOME:-$ANDROID_SDK_ROOT}"/build-tools/*/aapt2 | sort -V | tail -1)"
actual="$("$aapt2" dump permissions "$apk" |
  sed -n "s/^uses-permission: name='\([^']*\)'.*/\1/p" | sort -u)"
echo "Permissions in $apk:"
echo "$actual" | sed 's/^/  /'
unexpected="$(comm -23 <(echo "$actual") <(grep -v '^#' "$allowed" | sed '/^$/d' | sort -u))"
if [ -n "$unexpected" ]; then
  echo "::error::Permissions not covered by docs/store/android-permissions.txt:"
  echo "$unexpected" | sed 's/^/  /'
  exit 1
fi
echo "All permissions are declared for the store."
