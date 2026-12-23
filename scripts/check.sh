#!/usr/bin/env bash
# The check of a pull request, in one command: run it before every push. The
# job build of .github/workflows/publish.yml calls it on pull requests, so
# both run the same. Builds the whole site into _site, signed with a
# throwaway key; it never sees the real signing key and deploys nothing.
#
# Usage: check.sh [BUNDLE-DIR]
#
# Without BUNDLE-DIR it downloads the bundles of every app in apps.txt with
# gh; with it, it takes the *.flatpak files there (a narrow run while
# working: apps.txt and the releases are not checked).
#
# Installs missing apt packages. SITE_URL overrides the address written
# into the site.
set -euo pipefail
# A relative BUNDLE-DIR is meant from where the caller stands.
if (( $# )); then
  [[ -d $1 ]] || { echo "check.sh: no directory $1" >&2; exit 1; }
  bundles=$(realpath -- "$1")
  set -- "$bundles" "${@:2}"
fi
cd "$(dirname "${BASH_SOURCE[0]}")/.."

scripts/install-tools.sh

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

scripts/build-site.sh "$@"
echo "check: passed."
