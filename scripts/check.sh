#!/usr/bin/env bash
# The check of a pull request, in one command: run it before every push. The
# job build of .github/workflows/publish.yml calls it on pull requests, so
# both run the same. It never sees the real signing key and deploys
# nothing.
#
# Usage: check.sh [--live | BUNDLE-DIR]
#
#   (none)       apps.txt is well-formed; the tests in tests/: the choice
#                of bundles against recorded release lists, and
#                scripts/build-site.sh on them with bundles made on the
#                spot, signed with a throwaway key, into _site, also
#                with broken releases and a published site on 127.0.0.1;
#                the lines
#                of apps.txt that main does not have, against the apps'
#                real releases and the published site
#                (scripts/check-new-apps.sh)
#   BUNDLE-DIR   builds the site from the *.flatpak files there
#   --live       downloads the bundles of every app in apps.txt with gh
#                and builds the whole site, as the publishing run does,
#                but fails on an app without a usable release: before
#                changing how bundles are downloaded or imported
#
# Only a change to apps.txt asks GitHub for releases, and only for its
# new lines (with gh), and the published site whether it has their apps
# already: a broken release of another app must not turn every pull
# request here red, and a new line that would turn the publishing run red
# should not be merged (what is and is not seen: check-new-apps.sh). The
# lines are compared with main, fetched from origin.
# Installs missing apt packages. SITE_URL is the address written into
# the site and the published site that is asked about new lines
# (default https://flatpak.nexumia.de).
set -euo pipefail
mode=tests
case ${1:-} in
  '') ;;
  --live) mode=live; shift ;;
  -*) echo "usage: check.sh [--live | BUNDLE-DIR]" >&2; exit 2 ;;
  *)
    # A relative BUNDLE-DIR is meant from where the caller stands.
    [[ -d $1 ]] || { echo "check.sh: no directory $1" >&2; exit 1; }
    bundles=$(realpath -- "$1")
    set -- "$bundles" "${@:2}"
    mode=bundles
    ;;
esac
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# jq: tests/gh, the stand-in for gh, filters the recorded answers with it.
scripts/install-tools.sh jq

# The key and the downloaded bundles (build-site.sh uses mktemp) go away at
# the end. The key's directory ignores TMPDIR: gpg-agent's socket is in it,
# and a socket path must stay below 108 characters.
tmp=$(mktemp -d)
gnupg=$(mktemp -d /tmp/gnupg.XXXXXX)
cleanup() {
  gpgconf --homedir "$gnupg" --kill all || true
  rm -rf "$tmp" "$gnupg"
}
trap cleanup EXIT
export TMPDIR=$tmp GNUPGHOME=$gnupg
gpg --batch --passphrase '' --quick-gen-key \
  'phosh-apps check <check@invalid>' ed25519 sign 1d
GPG_KEY_ID=$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr/ {print $10; exit}')
export GPG_KEY_ID SITE_URL=${SITE_URL:-https://flatpak.nexumia.de}

# base_apps FILE: apps.txt of main on origin. Always main, also for a
# pull request on top of another: its base may hold the bad line. A plain
# fetch: --depth would cut the history of a shallow clone.
base_apps() {
  if git fetch --quiet origin main; then
    git show FETCH_HEAD:apps.txt > "$1"
  elif [[ ${GITHUB_ACTIONS:-} != true ]] && git show origin/main:apps.txt > "$1" 2>/dev/null; then
    echo "check: origin is not reachable (see above); comparing apps.txt with the origin/main that is here."
  else
    echo "check: cannot read apps.txt of main from origin" >&2
    return 1
  fi
}

if [[ $mode == tests ]]; then
  scripts/fetch-bundles.sh --check
  tests/test-fetch.sh
  tests/test-site.sh _site
  tests/test-keep-published.sh
  tests/test-new-apps.sh
  base_apps "$tmp/base-apps.txt"
  scripts/check-new-apps.sh "$tmp/base-apps.txt"
else
  scripts/build-site.sh "$@"
fi
echo "check: passed."
