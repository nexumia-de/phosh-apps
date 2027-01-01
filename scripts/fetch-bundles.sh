#!/usr/bin/env bash
# Downloads the latest bundles of every app in apps.txt with gh, or only
# checks apps.txt.
#
#   scripts/fetch-bundles.sh [--keep-going] DIR   download into DIR
#   scripts/fetch-bundles.sh --check              check the lines of
#                                                 apps.txt, no network
#
# Which release of an app is taken is the contract with the apps' Flatpak
# workflow (phosh-toolkit docs/app-repository.md, "Contract"):
#
#   owner/repo <app id>     the stable app from GitHub's "latest release"
#                           (never a pre-release) and, if present, the
#                           nightly app <app id>.Devel from the
#                           pre-release "nightly"
#   ... <app id> <tag>      the bundles of release <tag> instead (the ATL
#                           engine, a base app for app Flatpaks generated
#                           on the phone)
#   ... <app id> <prefix>v* one app of a repository with several (domus):
#                           the stable app from the newest release whose
#                           tag matches, the nightly app from the
#                           pre-release "<prefix>nightly"
#
# The bundles of a line land in DIR/<app id>/<channel>/, with the channel
# "stable", "nightly" or the <tag>; scripts/build-repo.sh takes from that
# path which app they may carry. A download that is not what GitHub
# recorded for the asset (its digest) fails the run. So does a listed app
# without its release, instead of silently disappearing from the
# repository, and a nightly release without bundles. With --keep-going
# none of this stops the other apps: the reason is printed and the
# channel's directory stays empty, which tells build-repo.sh that the app
# should be there. APPS_FILE names another list (tests).
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
apps_file=${APPS_FILE:-$root/apps.txt}

# Fails, as the pipeline it is read in, for a list that is missing or
# names no app.
lines() {
  grep -Ev '^\s*(#|$)' "$apps_file"
}

# check_lines: every line of apps.txt is one of the three forms above and
# is there once, and no two lines may publish the same app.
check_lines() {
  local app id tag rest prefix bad=0 seen=$'\n' ids=$'\n' listed
  listed=$(lines) || {
    [[ ! -f $apps_file ]] || echo "apps.txt lists no app" >&2
    return 1
  }
  while read -r app id tag rest; do
    if [[ ! $app =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]]; then
      echo "apps.txt: '$app' is not owner/repo" >&2; bad=1
    fi
    if [[ -n $rest ]]; then
      echo "apps.txt: $app: more than a repository, an app id and a tag" >&2; bad=1
    fi
    # The id is a directory name later on, and <id>.Devel and
    # <id>.Sources belong to the line of <id>.
    if [[ ! $id =~ ^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z_][A-Za-z0-9_-]*){2,}$ ]]; then
      echo "apps.txt: $app: '$id' is not an app id (owner/repo <app id> [<tag>])" >&2; bad=1
    elif [[ $id =~ \.(Devel|Sources)$ ]]; then
      echo "apps.txt: $app: give the id of the stable app, not $id" >&2; bad=1
    elif [[ $ids == *$'\n'"$id"$'\n'* ]]; then
      echo "apps.txt: $id is listed twice" >&2; bad=1
    fi
    ids+="$id"$'\n'
    if [[ $tag == *'*'* ]]; then
      prefix=${tag%v\*}
      if [[ $tag != "${prefix}v*" || -z $prefix ]]; then
        echo "$app: a tag pattern must be <prefix>v*, got $tag" >&2; bad=1
      fi
    fi
    # GitHub takes owner and repository in any spelling of upper and
    # lower case.
    if [[ $seen == *$'\n'"${app,,} $tag"$'\n'* ]]; then
      echo "apps.txt: $app $tag is listed twice" >&2; bad=1
    fi
    seen+="${app,,} $tag"$'\n'
  done <<<"$listed"
  return "$bad"
}

# Everything from GitHub comes through its REST API: `gh release` also asks
# GraphQL, which Claude Code's cloud sessions refuse.

# newest_release <owner/repo> <tag pattern>: the tag of the newest stable
# release that matches; nothing without one.
newest_release() {
  local app=$1 pattern=$2 page=1 count lines releases="" tag
  while :; do
    # First line: how many releases the page has, drafts included.
    lines=$(gh api "repos/$app/releases?per_page=100&page=$page" --jq \
      'length, (.[] | select((.draft or .prerelease) | not) | "\(.published_at) \(.tag_name)")') || return 1
    count=${lines%%$'\n'*}
    releases+=$(tail -n +2 <<<"$lines")$'\n'
    (( count == 100 )) || break
    page=$((page + 1))
  done
  while read -r _ tag; do
    # shellcheck disable=SC2053  # the right side is a pattern
    if [[ $tag == $pattern ]]; then echo "$tag"; break; fi
  done < <(sort -r <<<"$releases")
}

# download <owner/repo> <latest | tags/<tag>> <dir>: the bundles of a
# release, each compared with the digest GitHub computed at the upload
# (assets from before mid-2025 have none).
download() {
  local app=$1 release=$2 dir=$3 assets id digest name got
  assets=$(gh api "repos/$app/releases/$release" --jq \
    '.assets[] | select(.name | endswith(".flatpak")) | "\(.id) \(.digest // "-") \(.name)"') || return 1
  [[ -n $assets ]] || { echo "$app: no *.flatpak in release $release" >&2; return 1; }
  mkdir -p "$dir"
  while read -r id digest name; do
    gh api -H 'Accept: application/octet-stream' \
      "repos/$app/releases/assets/$id" > "$dir/$name" || return 1
    if [[ $digest != sha256:* ]]; then
      echo "$app: GitHub has no sha256 digest for $name; taken unchecked"
      continue
    fi
    got=sha256:$(sha256sum < "$dir/$name" | cut -d ' ' -f 1)
    if [[ $got != "$digest" ]]; then
      echo "$app: $name is not the uploaded file: $got, GitHub has $digest" >&2
      return 1
    fi
  done <<<"$assets"
}

# take <owner/repo> <latest | tags/<tag>> <dir> [<message>]: download,
# or after a failure, with --keep-going, an empty directory.
take() {
  local app=$1 release=$2 dir=$3 message=${4:-}
  if download "$app" "$release" "$dir"; then return 0; fi
  [[ -z $message ]] || echo "$message" >&2
  nothing "$dir"
}

# nothing <dir>: a channel that should have bundles and has none.
nothing() {
  [[ -n $keep_going ]] || return 1
  rm -rf "$1"
  mkdir -p "$1"
}

# take_nightly <owner/repo> <tag> <dir>: the nightly release, if there is
# one. Only GitHub's 404 says that there is none; after any other error
# the nightly app would silently disappear.
take_nightly() {
  local app=$1 tag=$2 dir=$3 error
  if error=$(gh api "repos/$app/releases/tags/$tag" 2>&1 >/dev/null); then
    take "$app" "tags/$tag" "$dir"
  elif [[ $error != *"HTTP 404"* ]]; then
    echo "$app: cannot ask for release $tag: $error" >&2
    nothing "$dir"
  fi
}

fetch() {
  local bundles=$1 app id tag dir prefix stable
  lines | while read -r app id tag; do
    dir=$bundles/$id
    if [[ $tag == *'*'* ]]; then
      prefix=${tag%v\*}
      stable=$(newest_release "$app" "$tag") || stable=''
      if [[ -n $stable ]]; then
        take "$app" "tags/$stable" "$dir/stable"
      else
        echo "$app has no stable release $tag" >&2
        nothing "$dir/stable"
      fi
      take_nightly "$app" "${prefix}nightly" "$dir/nightly"
    elif [[ -n $tag ]]; then
      take "$app" "tags/$tag" "$dir/$tag" "$app has no release $tag"
    else
      take "$app" latest "$dir/stable" \
        "$app has no stable release (a tag v<version>)"
      take_nightly "$app" nightly "$dir/nightly"
    fi
  done
}

keep_going=
if [[ ${1:-} == --keep-going ]]; then keep_going=1; shift; fi
case ${1:-} in
  --check)
    check_lines
    echo "apps.txt: $(lines | wc -l) lines, all well-formed."
    ;;
  '' | -*)
    echo "usage: fetch-bundles.sh [--keep-going] DIR | --check" >&2
    exit 2
    ;;
  *)
    # Also here: build-repo.sh relies on the ids.
    check_lines
    fetch "$1"
    ;;
esac
