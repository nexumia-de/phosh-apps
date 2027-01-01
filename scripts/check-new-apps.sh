#!/usr/bin/env bash
# Checks the lines of apps.txt that an older apps.txt does not have
# against the apps' real releases: downloads their bundles with gh and
# imports them, as the publishing run does. A new line that would turn
# that run red (a mistyped repository, an app without its first release, a
# release without aarch64, a tag that is not there, an app id the bundles
# do not carry) is found before it is merged; lines that were there
# before are not asked, so a broken release of another app does not
# matter here.
#
# The new lines are imported on their own. That none of them publishes an
# app that another line has already needs no release and is not asked
# here: an app id may be on one line only, for the whole list
# (fetch-bundles.sh --check, which check.sh runs first), and a line brings
# only the app it names (build-repo.sh). On a branch that is behind main
# the lines it lacks are not seen.
#
#   GPG_KEY_ID=<fingerprint> scripts/check-new-apps.sh BASE-APPS-FILE
#
# BASE-APPS-FILE is apps.txt as the base branch has it. GNUPGHOME holds
# the key the throwaway repository is signed with. APPS_FILE names
# another current list (tests).
set -euo pipefail
(( $# == 1 )) || { echo "usage: check-new-apps.sh BASE-APPS-FILE" >&2; exit 2; }
scripts=$(cd "$(dirname "$0")" && pwd)
current=${APPS_FILE:-$scripts/../apps.txt}
base=$1

# Lines as fetch-bundles.sh reads them: "owner/repo <app id> [tag]".
listed() {
  { grep -Ev '^\s*(#|$)' "$1" || true; } |
    while read -r app rest; do echo "$app${rest:+ $rest}"; done | sort -u
}

new=$(comm -23 <(listed "$current") <(listed "$base"))
if [[ -z $new ]]; then
  echo "check-new-apps: no new or changed line in apps.txt."
  exit 0
fi
echo "check-new-apps: new or changed in apps.txt, checked against the releases:"
echo "  ${new//$'\n'/$'\n'  }"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
echo "$new" > "$tmp/apps.txt"
APPS_FILE=$tmp/apps.txt "$scripts/fetch-bundles.sh" "$tmp/bundles"
"$scripts/build-repo.sh" --complete "$tmp/bundles" "$tmp/repo" >"$tmp/import.log" 2>&1 || {
  tail -n 20 "$tmp/import.log" >&2
  exit 1
}
# What the run passes with but should be seen (a nightly app without an
# architecture).
grep '^::warning::' "$tmp/import.log" || true
echo "check-new-apps: passed."
