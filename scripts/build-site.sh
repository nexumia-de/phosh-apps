#!/usr/bin/env bash
# Builds the static Flatpak repository site from the latest bundles of every
# app in apps.txt.
#
#   SITE_URL=https://flatpak.nexumia.de GPG_KEY_ID=<fingerprint> \
#     scripts/build-site.sh [--keep-published FILE] [bundle-dir] [out-dir]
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
#   keep-published.sh  called by build-repo.sh with --keep-published: an
#                      app without a usable release stays as the site at
#                      SITE_URL has it, and FILE names it
#   write-site.sh      the remote file, one .flatpakref per app and the
#                      index page
#
# The publishing run uses --keep-published, so that one broken release does
# not stop the other apps; without it the first one fails the build.
#
# GNUPGHOME must hold the secret signing key.
set -euo pipefail

: "${SITE_URL:?set SITE_URL}" "${GPG_KEY_ID:?set GPG_KEY_ID}"

scripts=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$scripts")
fetch=() complete=(--complete)
if [[ ${1:-} == --keep-published ]]; then
  : "${2:?--keep-published needs a FILE}"
  fetch=(--keep-going) complete=(--keep-published "$2")
  shift 2
fi
bundles=${1:-}
out=${2:-$root/_site}

if [[ -z $bundles ]]; then
  bundles=$(mktemp -d)
  "$scripts/fetch-bundles.sh" "${fetch[@]}" "$bundles"
else
  # Files from anywhere, not sorted by app and channel.
  complete=()
fi

rm -rf "$out"
mkdir -p "$out"
"$scripts/build-repo.sh" "${complete[@]}" "$bundles" "$out/repo"
"$scripts/write-site.sh" "$out"
