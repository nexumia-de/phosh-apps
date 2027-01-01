#!/usr/bin/env bash
# Imports Flatpak bundles into a new signed ostree repository.
#
#   GPG_KEY_ID=<fingerprint> scripts/build-repo.sh [--complete] BUNDLE-DIR REPO
#
# Every *.flatpak below BUNDLE-DIR is imported and signed; GNUPGHOME must
# hold the secret signing key. With --complete, BUNDLE-DIR is what
# scripts/fetch-bundles.sh wrote, and the run fails if a stable release
# lacks the stable app (not only .Devel or the sources) for an
# architecture in STABLE_ARCHES, or a release <tag> brings no app at all.
set -euo pipefail

complete=
if [[ ${1:-} == --complete ]]; then complete=1; shift; fi
if (( $# != 2 )); then
  echo "usage: build-repo.sh [--complete] BUNDLE-DIR REPO" >&2
  exit 2
fi
: "${GPG_KEY_ID:?set GPG_KEY_ID}"
bundles=$1 repo=$2
# Architectures every stable app must be published for.
STABLE_ARCHES=${STABLE_ARCHES:-x86_64 aarch64}
# shellcheck source=scripts/site-config.sh
. "$(dirname "$0")/site-config.sh"

ostree init --mode=archive --repo="$repo"
sign=(--gpg-sign="$GPG_KEY_ID")
[[ -n ${GNUPGHOME:-} ]] && sign+=(--gpg-homedir="$GNUPGHOME")

shopt -s nullglob globstar
files=("$bundles"/**/*.flatpak)
(( ${#files[@]} )) || { echo "no bundles found in $bundles" >&2; exit 1; }
declare -A added # bundle directory -> the refs its bundles added
for f in "${files[@]}"; do
  echo "Importing $f"
  before=$(ostree refs --repo="$repo" | sort)
  # Keeps the bundle's commit id, so re-publishing an unchanged app does
  # not show up as an update on the phone.
  flatpak build-import-bundle "${sign[@]}" "$repo" "$f"
  added[$(dirname "$f")]+=$(comm -13 <(echo "$before") <(ostree refs --repo="$repo" | sort))$'\n'
done

# Every downloaded app must bring its stable app, not only .Devel or the
# sources: the stable release on every architecture in STABLE_ARCHES, a
# release <tag> on at least one.
if [[ -n $complete ]]; then
  missing=()
  for dir in "$bundles"/*/*/; do
    dir=${dir%/} channel=${dir##*/} app=${dir%/*}
    app=${app##*/} app=${app/_//}
    [[ $channel == nightly ]] && continue
    refs=$(grep -E '^app/[^/]+/' <<<"${added[$dir]:-}" | grep -Ev '^app/[^/]+\.Devel/' || true)
    if [[ $channel == stable ]]; then
      for arch in $STABLE_ARCHES; do
        grep -q "^app/[^/]*/$arch/" <<<"$refs" || missing+=("$app: no stable app for $arch")
      done
    elif [[ -z $refs ]]; then
      missing+=("$app: no app in release $channel")
    fi
  done
  if (( ${#missing[@]} )); then
    printf '::error::%s\n' "${missing[@]}" >&2
    exit 1
  fi
fi
flatpak build-update-repo "${sign[@]}" --title="$TITLE" \
  --default-branch=master --prune "$repo"
