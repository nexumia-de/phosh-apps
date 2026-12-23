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
cd "$(dirname "${BASH_SOURCE[0]}")/.."

scripts/install-tools.sh

# The key and the downloaded bundles (build-site.sh uses mktemp) go away
# with this directory.
tmp=$(mktemp -d)
cleanup() {
  gpgconf --homedir "$tmp/gnupg" --kill all || true
  rm -rf "$tmp"
}
trap cleanup EXIT
export TMPDIR=$tmp GNUPGHOME=$tmp/gnupg
install -d -m 700 "$GNUPGHOME"
gpg --batch --passphrase '' --quick-gen-key \
  'phosh-apps check <check@invalid>' ed25519 sign 1d
GPG_KEY_ID=$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr/ {print $10; exit}')
export GPG_KEY_ID SITE_URL=${SITE_URL:-https://flatpak.nexumia.de}

scripts/build-site.sh "$@"
echo "check: passed."
