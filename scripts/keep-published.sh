#!/usr/bin/env bash
# Takes an app for one architecture, with its sources, from the published
# site into a repository that is being built: what the site has now stays
# when the app's release brings nothing usable. The commits are copied as
# they are, so the phone sees no update.
#
#   GPG_KEY_ID=<fingerprint> SITE_URL=https://flatpak.nexumia.de \
#     scripts/keep-published.sh REPO APP-ID ARCH
#
# Only commits signed with GPG_KEY_ID are taken. Ends with
#   0   the app is in REPO
#   1   the site answers, and does not have the app
#   2   not known or not taken: no clear answer, a failed download,
#       another signature. Publishing without the app would then remove
#       the only good copy, so the caller must stop. Before that it is
#       tried three times, RETRY_PAUSE seconds (5) apart: GitHub Pages
#       answers a pull's many requests with a 503 now and then, which
#       ostree does not try again by itself.
set -euo pipefail
(( $# == 3 )) || { echo "usage: keep-published.sh REPO APP-ID ARCH" >&2; exit 2; }
: "${GPG_KEY_ID:?set GPG_KEY_ID}" "${SITE_URL:?set SITE_URL}"
repo=$1 id=$2 arch=$3 site=${SITE_URL%/}
# shellcheck source=scripts/published.sh
. "$(dirname "$0")/published.sh"

tmp=$(mktemp -d)
cleanup() {
  # The remote's settings and key are not part of what is published.
  ostree remote delete --if-exists --repo="$repo" published >/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT

unknown() {
  echo "keep-published: $site: $(tr '\n' ' ' < "$tmp/log")" >&2
  exit 2
}
# has <ref>: as published, but without a clear answer the script ends.
has() {
  local state try
  for try in 1 2 3; do
    (( try == 1 )) || sleep "${RETRY_PAUSE:-5}"
    state=0
    published "$site" "$1" "$tmp/log" || state=$?
    (( state == 2 )) || return "$state"
  done
  unknown
}
# pull <ref>...: what an attempt has downloaded is used by the next.
pull() {
  local try
  for try in 1 2 3; do
    (( try == 1 )) || sleep "${RETRY_PAUSE:-5}"
    if ostree pull --repo="$repo" --mirror published "$@"; then return 0; fi
  done
  return 1
}

# A ref every published repository has (flatpak build-update-repo writes
# it): without it a 404 says nothing about the app.
has appstream2/x86_64 || {
  echo "no repo/refs/heads/appstream2/x86_64" > "$tmp/log"; unknown; }
app=app/$id/$arch/master sources=runtime/$id.Sources/$arch/master
has "$app" || exit 1
refs=("$app")
if has "$sources"; then refs+=("$sources"); fi

{
  gpg --export "$GPG_KEY_ID" > "$tmp/key.gpg" &&
    ostree remote add --repo="$repo" --set=gpg-verify=true \
      --gpg-import="$tmp/key.gpg" published "$site/repo" &&
    pull "${refs[@]}"
} >"$tmp/log" 2>&1 || unknown
