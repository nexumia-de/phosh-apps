#!/usr/bin/env bash
# Checks the lines of apps.txt that an older apps.txt does not have
# against the apps' real releases: downloads their bundles with gh and
# imports them, as the publishing run does. A new line that would stop
# that run (a mistyped repository, an app without its first release, a
# release without aarch64, a tag that is not there, an app id the bundles
# do not carry) is found before it is merged; lines that were there
# before are not asked, so a broken release of another app does not
# matter here.
#
# The new lines are imported on their own, so an app that a line from
# before already brings would not be seen, and the publishing run, which
# imports both, fails on the second. That is asked of the published site
# (SITE_URL), not of the other apps' releases: an app of a new line that
# the site already has is refused, unless the change also removes or
# changes a line, which is how an app moves to another repository or
# release. The site answers 200 for a ref it has and 404 for one it has
# not; any other answer, or none, means that this ref was not compared,
# and a note says so, unless another ref that the site has refuses the
# line anyway.
#
# Not seen, besides that: a clash hidden behind a removed or changed
# line; a clash with an app whose line is merged but not published yet
# (the site is older than apps.txt); and, run on a branch that is behind
# main, the lines the branch lacks count as removed. The other way
# round, a site that still has an app whose line is gone from main
# refuses a new line for it until the next publishing run.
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

# note <text>: something the reader of the run must see, though it passes.
note() {
  if [[ ${GITHUB_ACTIONS:-} == true ]]; then echo "::warning::$1"; else echo "check-new-apps: note: $1"; fi
}

# published <ref>: 0 if the site's repository has this ref (an archive
# repository serves one file per ref), 1 if it answers 404, 2 for any
# other answer (a redirect is not followed) or none; why is in site.log.
published() {
  local code
  code=$(curl -sS -m 15 -o /dev/null -w '%{http_code}' \
    "$site/repo/refs/heads/$1" 2>"$tmp/site.log") || return 2
  case $code in
    200) return 0 ;;
    404) return 1 ;;
    *) echo "HTTP $code for repo/refs/heads/$1" > "$tmp/site.log"; return 2 ;;
  esac
}

site=${SITE_URL:-}
site=${site%/}
refs=$(ostree refs --repo="$tmp/repo" | grep '^app/' | sort)
gone=$(comm -13 <(listed "$current") <(listed "$base"))
if [[ -z $site ]]; then
  note "SITE_URL is not set: not compared with the apps that are published already."
else
  twice=() compared=1 why=''
  # why_not: the site gave no yes or no; the reason is in site.log, and
  # empty when curl died without a word.
  why_not() {
    compared=0
    why=$(tr '\n' ' ' < "$tmp/site.log")
    why=${why% }
    why=${why:-curl gave no reason}
  }
  # A ref every published repository has (flatpak build-update-repo
  # writes it): without it this is not the site, or not as it is read.
  state=0; published appstream2/x86_64 || state=$?
  case $state in
    1) compared=0 why="no repo/refs/heads/appstream2/x86_64" ;;
    2) why_not ;;
  esac
  if (( compared )); then
    # Every ref is asked, also after one without an answer: one that the
    # site has is a clash whatever the others say.
    for ref in $refs; do
      state=0; published "$ref" || state=$?
      case $state in
        0) twice+=("$ref") ;;
        2) why_not ;;
      esac
    done
  fi
  if (( ${#twice[@]} )) && [[ -z $gone ]]; then
    printf '::error::%s is already published by a line that stays in apps.txt; remove or change that line if the app moves\n' "${twice[@]}" >&2
    echo "check-new-apps: if no line of apps.txt brings this app any more, the site is older than apps.txt: wait for the next publishing run." >&2
    exit 1
  fi
  if (( ${#twice[@]} )); then
    note "already published: ${twice[*]}. Taken as a move, because the change also removes or changes: ${gone//$'\n'/, }."
  fi
  if (( ! compared )); then
    note "the published site $site does not answer as expected ($why): not compared with the apps that are published already."
  fi
fi
echo "check-new-apps: passed."
