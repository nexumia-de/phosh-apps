#!/usr/bin/env bash
# Builds the static Flatpak repository site from the latest bundles of every
# app in apps.txt.
#
#   SITE_URL=https://flatpak.nexumia.de GPG_KEY_ID=<fingerprint> \
#     scripts/build-site.sh [bundle-dir] [out-dir]
#
# Three steps, one script each:
#
#   fetch-bundles.sh   without a bundle-dir argument: downloads the bundles
#                      of every app in apps.txt with gh (which release of
#                      an app is taken: see there)
#   build-repo.sh      imports them into a new signed repository,
#                      <out-dir>/repo; after a download it fails if a
#                      bundle carries another app than its line in
#                      apps.txt names, or a stable release lacks the
#                      stable app for an architecture in STABLE_ARCHES
#   write-site.sh      the remote file, one .flatpakref per app and the
#                      index page
#
# GNUPGHOME must hold the secret signing key.
set -euo pipefail

: "${SITE_URL:?set SITE_URL}" "${GPG_KEY_ID:?set GPG_KEY_ID}"

scripts=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$scripts")
bundles=${1:-}
out=${2:-$root/_site}

complete=()
if [[ -z $bundles ]]; then
  bundles=$(mktemp -d)
  "$scripts/fetch-bundles.sh" "$bundles"
  complete=(--complete)
fi

rm -rf "$out"
mkdir -p "$out"
"$scripts/build-repo.sh" "${complete[@]}" "$bundles" "$out/repo"
"$scripts/write-site.sh" "$out"
