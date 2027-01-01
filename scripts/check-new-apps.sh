#!/usr/bin/env bash
# Checks the lines of apps.txt that an older apps.txt does not have
# against the apps' real releases: downloads their bundles with gh and
# imports them, as the publishing run does. A new line that would stop
# that run (a mistyped repository, an app without its first release, a
# release without aarch64, a tag that is not there) is found before it is
# merged; lines that were there before are not asked, so a broken release
# of another app does not matter here.
#
# The new lines are imported on their own, so an app that a line from
# before already brings would not be seen, and the publishing run, which
# imports both, fails on the second. That is asked of the published site
# (SITE_URL), not of the other apps' releases: an app id of a new line
# that the site already has is refused, unless the change also removes
# or changes a line, which is how an app moves to another repository or
# release. Not seen: a clash hidden behind such a removed line, and any
# clash while the site cannot be reached (a note says so).
#
#   GPG_KEY_ID=<fingerprint> SITE_URL=https://flatpak.nexumia.de \
#     scripts/check-new-apps.sh BASE-APPS-FILE
#
# BASE-APPS-FILE is apps.txt as the base branch has it. GNUPGHOME holds
# the key the throwaway repository is signed with. APPS_FILE names
# another current list (tests).
set -euo pipefail
(( $# == 1 )) || { echo "usage: check-new-apps.sh BASE-APPS-FILE" >&2; exit 2; }
scripts=$(cd "$(dirname "$0")" && pwd)
current=${APPS_FILE:-$scripts/../apps.txt}
base=$1

# Lines as fetch-bundles.sh reads them: "owner/repo [tag]".
listed() {
  { grep -Ev '^\s*(#|$)' "$1" || true; } |
    while read -r app tag; do echo "$app${tag:+ $tag}"; done | sort -u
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

# note <text>: something the reader of the run must see, though it passes.
note() {
  if [[ ${GITHUB_ACTIONS:-} == true ]]; then echo "::warning::$1"; else echo "check-new-apps: note: $1"; fi
}

# published <ref>: the site's repository has this ref (an archive
# repository serves one file per ref).
published() {
  curl -fsS -m 15 -o /dev/null "$site/repo/refs/heads/$1" 2>/dev/null
}

site=${SITE_URL:-}
site=${site%/}
refs=$(ostree refs --repo="$tmp/repo" | grep '^app/' | sort)
gone=$(comm -13 <(listed "$current") <(listed "$base"))
if [[ -z $site ]]; then
  note "SITE_URL is not set: not compared with the apps that are published already."
elif ! curl -fsS -m 15 -o /dev/null "$site/repo/config" 2>"$tmp/site.log"; then
  note "the published site $site cannot be reached ($(tr '\n' ' ' < "$tmp/site.log")): not compared with the apps that are published already."
else
  twice=()
  for ref in $refs; do
    if published "$ref"; then twice+=("$ref"); fi
  done
  if (( ${#twice[@]} )) && [[ -n $gone ]]; then
    note "already published: ${twice[*]}. Taken as a move, because the change also removes or changes: ${gone//$'\n'/, }."
  elif (( ${#twice[@]} )); then
    printf '::error::%s is already published by a line that stays in apps.txt; remove or change that line if the app moves\n' "${twice[@]}" >&2
    exit 1
  fi
fi
echo "check-new-apps: passed."
