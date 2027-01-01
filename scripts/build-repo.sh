#!/usr/bin/env bash
# Imports Flatpak bundles into a new signed ostree repository.
#
#   GPG_KEY_ID=<fingerprint> \
#     scripts/build-repo.sh [--complete | --keep-published FILE] BUNDLE-DIR REPO
#
# Every *.flatpak below BUNDLE-DIR is imported and signed; GNUPGHOME must
# hold the secret signing key. With --complete, BUNDLE-DIR is what
# scripts/fetch-bundles.sh wrote, <app id>/<channel>/*.flatpak, and the
# run fails if
#   - a bundle carries anything but the app of its line in apps.txt:
#     <app id> and <app id>.Sources, from the channel "nightly"
#     <app id>.Devel and <app id>.Devel.Sources;
#   - a stable release lacks the stable app (not only the sources) for an
#     architecture in STABLE_ARCHES, or a release <tag> brings no app.
# A nightly release that lacks an architecture is only warned about: its
# files are replaced one by one on every push, and one app's nightly
# must not hold up the updates of all others.
# --keep-published FILE is --complete for the publishing run: an app that
# is missing does not fail the run, but stays as the published site
# (SITE_URL) has it, for each missing architecture and with its sources
# (scripts/keep-published.sh); one the site does not have either is left
# out. Every missing app of a stable release or a release <tag> is
# written to FILE, one line each, for the workflow to end red after the
# deployment; a nightly app is only warned about. When the site gives no
# clear answer the run fails: publishing would remove the app's last good
# build.
# Always refused: two bundles with different builds of the same ref, of
# which the one imported last would win.
set -euo pipefail

complete='' problems=''
case ${1:-} in
  --complete) complete=1; shift ;;
  --keep-published) complete=1 problems=${2:-}; shift 2 || shift ;;
esac
if (( $# != 2 )); then
  echo "usage: build-repo.sh [--complete | --keep-published FILE] BUNDLE-DIR REPO" >&2
  exit 2
fi
: "${GPG_KEY_ID:?set GPG_KEY_ID}"
bundles=$1 repo=$2
# Architectures every stable app must be published for.
STABLE_ARCHES=${STABLE_ARCHES:-x86_64 aarch64}
# shellcheck source=scripts/site-config.sh
. "$(dirname "$0")/site-config.sh"
if [[ -n $problems ]]; then : "${SITE_URL:?set SITE_URL}"; : > "$problems"; fi

ostree init --mode=archive --repo="$repo"
sign=(--gpg-sign="$GPG_KEY_ID")
[[ -n ${GNUPGHOME:-} ]] && sign+=(--gpg-homedir="$GNUPGHOME")

shopt -s nullglob globstar
files=("$bundles"/**/*.flatpak)
(( ${#files[@]} )) || { echo "no bundles found in $bundles" >&2; exit 1; }
declare -A added # bundle directory -> the refs its bundles added
declare -A commit_of # ref -> its commit, for all refs imported so far
wrong=()

# own <ref> <app id> <channel>: whether a line of apps.txt with this app
# id may publish the ref from this channel.
own() {
  local kind name id=$2
  IFS=/ read -r kind name _ <<<"$1"
  [[ $3 == nightly ]] && id+=.Devel
  [[ $kind/$name == "app/$id" || $kind/$name == "runtime/$id.Sources" ]]
}

for f in "${files[@]}"; do
  echo "Importing $f"
  # Keeps the bundle's commit id, so re-publishing an unchanged app does
  # not show up as an update on the phone.
  flatpak build-import-bundle "${sign[@]}" "$repo" "$f"
  dir=$(dirname "$f")
  # Commits are compared too: a bundle that replaces a ref adds none.
  refs=$(ostree refs --revision --repo="$repo")
  while read -r ref commit; do
    [[ ${commit_of[$ref]:-} == "$commit" ]] && continue
    [[ -z ${commit_of[$ref]:-} ]] ||
      wrong+=("${f#"$bundles"/}: another bundle has a different $ref")
    commit_of[$ref]=$commit
    added[$dir]+=$ref$'\n'
    if [[ -n $complete ]]; then
      channel=${dir##*/} app=${dir%/*} app=${app##*/}
      own "$ref" "$app" "$channel" ||
        wrong+=("${f#"$bundles"/}: carries $ref, which the line of $app in apps.txt may not publish from $channel")
    fi
  done <<<"$refs"
done
if (( ${#wrong[@]} )); then
  printf '::error::%s\n' "${wrong[@]}" >&2
  exit 1
fi

# lacks <app> <channel> <arch, empty for a release <tag>>: the release did
# not bring this app.
lacks() {
  local app=$1 channel=$2 arch=$3 id=$1 what state
  local arches=$arch kept=''
  case $channel in
    stable) what="no stable app for $arch" ;;
    nightly) what="no nightly app for $arch" id+=.Devel ;;
    *) what="no app in release $channel" arches=$STABLE_ARCHES ;;
  esac
  if [[ -n $problems ]]; then
    for arch in $arches; do
      state=0
      "$(dirname "$0")/keep-published.sh" "$repo" "$id" "$arch" || state=$?
      case $state in
        0) kept+=" $arch" ;;
        1) ;;
        *)
          echo "::error::$app: $what, and the published $id for $arch cannot be kept; nothing is published" >&2
          exit 1
          ;;
      esac
    done
    if [[ -n $kept ]]; then
      what+="; the published one stays (${kept# })"
    else
      what+="; none is published either, left out"
    fi
  fi
  if [[ $channel == nightly ]]; then
    echo "::warning::$app: $what"
  else
    missing+=("$app: $what")
  fi
}

# Every downloaded app must bring its app, not only the sources: the
# stable release on every architecture in STABLE_ARCHES, a release <tag>
# on at least one.
if [[ -n $complete ]]; then
  missing=()
  for dir in "$bundles"/*/*/; do
    dir=${dir%/} channel=${dir##*/} app=${dir%/*}
    app=${app##*/}
    refs=$(grep '^app/' <<<"${added[$dir]:-}" || true)
    if [[ $channel == stable || $channel == nightly ]]; then
      for arch in $STABLE_ARCHES; do
        grep -q "^app/[^/]*/$arch/" <<<"$refs" || lacks "$app" "$channel" "$arch"
      done
    elif [[ -z $refs ]]; then
      lacks "$app" "$channel" ""
    fi
  done
  if (( ${#missing[@]} )); then
    printf '::error::%s\n' "${missing[@]}" >&2
    [[ -n $problems ]] || exit 1
    printf '%s\n' "${missing[@]}" > "$problems"
  fi
fi
flatpak build-update-repo "${sign[@]}" --title="$TITLE" \
  --default-branch=master --prune "$repo"
