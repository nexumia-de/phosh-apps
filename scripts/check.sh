#!/usr/bin/env bash
# The check of a pull request, in one command: run it before every push. The
# job build of .github/workflows/publish.yml calls it on pull requests, so
# both run the same. It needs no network besides apt and never sees the
# real signing key; it deploys nothing.
#
# Usage: check.sh [--live | BUNDLE-DIR]
#
#   (none)       apps.txt is well-formed; scripts/fetch-bundles.sh picks
#                the right bundles from recorded release lists
#                (tests/test-fetch.sh); the site is built into _site from
#                bundles made on the spot, signed with a throwaway key
#                (tests/test-site.sh)
#   BUNDLE-DIR   builds the site from the *.flatpak files there
#   --live       downloads the bundles of every app in apps.txt with gh
#                and builds the whole site, as the publishing run does:
#                before changing how bundles are downloaded or imported
#
# A pull request is checked without the apps' releases: a broken release
# of one app must not turn every pull request here red (the publishing
# run still fails on it). Installs missing apt packages. SITE_URL
# overrides the address written into the site.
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

if [[ $mode == tests ]]; then
  scripts/fetch-bundles.sh --check
  tests/test-fetch.sh
  tests/test-site.sh _site
else
  scripts/build-site.sh "$@"
fi
echo "check: passed."
