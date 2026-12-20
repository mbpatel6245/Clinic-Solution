#!/usr/bin/env bash
# Picks the address that serves the web app today and writes it to
# $GITHUB_ENV as CPANEL_DOMAIN.
#
# uvilo.in is the public address once its DNS points at HostGator and it
# serves the app. Until then (parked page, no DNS, no certificate) deploys go
# to clinic.orbyteza.com and UVILO_REDIRECTS=off, so web/.htaccess is shipped
# without the redirects to uvilo.in and the current site keeps working.
set -euo pipefail

primary="${PRIMARY_DOMAIN:-uvilo.in}"
fallback="${FALLBACK_DOMAIN:-clinic.orbyteza.com}"

serves_app() {
  # Every deploy writes the commit SHA to deployment.txt; a parked or
  # placeholder page never answers with one.
  curl --fail --silent --location --connect-timeout 10 --max-time 20 \
    "https://$1/deployment.txt?probe=${GITHUB_RUN_ID:-local}" 2>/dev/null |
    head -n 1 | grep -Eq '^[0-9a-f]{40}$'
}

if serves_app "$primary"; then
  domain="$primary"
  redirects=on
elif serves_app "$fallback"; then
  domain="$fallback"
  redirects=off
  echo "::warning::$primary does not serve the app yet (DNS, cPanel domain or SSL not set up). Deploying to $fallback without the redirects to $primary. See docs/release/domain-uvilo.md."
else
  echo "Neither $primary nor $fallback serves the app." >&2
  exit 1
fi

echo "Live address: $domain (uvilo.in redirects: $redirects)"
if [[ -n "${GITHUB_ENV:-}" ]]; then
  printf 'CPANEL_DOMAIN=%s\nUVILO_REDIRECTS=%s\n' "$domain" "$redirects" >> "$GITHUB_ENV"
fi
