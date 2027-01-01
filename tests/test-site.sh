#!/usr/bin/env bash
# scripts/build-repo.sh and scripts/write-site.sh on the bundles of
# tests/make-bundles.sh: the repository is signed and complete, the site
# lists the apps. No network. GNUPGHOME holds the key GPG_KEY_ID
# (scripts/check.sh makes a throwaway one).
#
# Usage: test-site.sh OUT        the site stays in OUT
set -euo pipefail
(( $# == 1 )) || { echo "usage: test-site.sh OUT" >&2; exit 2; }
: "${GPG_KEY_ID:?set GPG_KEY_ID}" "${GNUPGHOME:?set GNUPGHOME}"
here=$(cd "$(dirname "$0")" && pwd)
scripts=$here/../scripts
out=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export SITE_URL=${SITE_URL:-https://flatpak.example.org}

failed=0
fail() { echo "FAILED: $*" >&2; failed=1; }
has() { grep -qF -- "$2" "$1" || fail "$1 lacks: $2"; }

"$here/make-bundles.sh" "$tmp/bundles"

# A stable release without the app for one architecture is refused.
cp -r "$tmp/bundles" "$tmp/partial"
rm "$tmp/partial/example_fixture/stable/org.example.Fixture-aarch64.flatpak"
if output=$("$scripts/build-repo.sh" --complete "$tmp/partial" "$tmp/partial-repo" 2>&1); then
  fail "a stable release without aarch64 passed"
elif [[ $output != *"example/fixture: no stable app for aarch64"* ]]; then
  fail "without aarch64: $output"
fi
# Only the nightly app in the stable release is refused as well.
mkdir -p "$tmp/devel/example_fixture"
cp -r "$tmp/bundles/example_fixture/nightly" "$tmp/devel/example_fixture/stable"
if "$scripts/build-repo.sh" --complete "$tmp/devel" "$tmp/devel-repo" >/dev/null 2>&1; then
  fail "a stable release with only .Devel passed"
fi

rm -rf "$out"
mkdir -p "$out"
"$scripts/build-repo.sh" --complete "$tmp/bundles" "$out/repo"
"$scripts/write-site.sh" "$out"

refs=$(ostree refs --repo="$out/repo" | grep '^app/' | sort)
want="app/org.example.Fixture.Devel/aarch64/master
app/org.example.Fixture.Devel/x86_64/master
app/org.example.Fixture/aarch64/master
app/org.example.Fixture/x86_64/master"
[[ $refs == "$want" ]] || fail "refs: $refs"

# Signed with the key the site publishes: a client that knows only the
# GPGKey of the remote file pulls every app, which checks the summary's
# and each commit's signature.
sed -n 's/^GPGKey=//p' "$out/nexumia.flatpakrepo" | base64 -d > "$tmp/key.gpg"
ostree init --repo="$tmp/client" --mode=bare-user-only
ostree remote add --repo="$tmp/client" --set=gpg-verify-summary=true \
  --gpg-import="$tmp/key.gpg" site "file://$(realpath "$out/repo")" >/dev/null
for ref in $refs; do
  ostree pull --repo="$tmp/client" site "$ref" >/dev/null 2>"$tmp/pull.log" ||
    fail "$ref: a client with the published key refuses it: $(cat "$tmp/pull.log")"
done
# And not without it: another key does not open the repository.
other=$(mktemp -d /tmp/gnupg.XXXXXX)
gpg --homedir "$other" --batch --passphrase '' --quick-gen-key \
  'phosh-apps other <other@invalid>' ed25519 sign 1d 2>/dev/null
gpg --homedir "$other" --export > "$tmp/other.gpg"
gpgconf --homedir "$other" --kill all || true
rm -rf "$other"
ostree init --repo="$tmp/stranger" --mode=bare-user-only
ostree remote add --repo="$tmp/stranger" --set=gpg-verify-summary=true \
  --gpg-import="$tmp/other.gpg" site "file://$(realpath "$out/repo")" >/dev/null
if ostree pull --repo="$tmp/stranger" site "${refs%%$'\n'*}" >/dev/null 2>&1; then
  fail "a client with another key accepts the repository"
fi

key=$(gpg --export "$GPG_KEY_ID" | base64 -w0)
has "$out/nexumia.flatpakrepo" "Url=$SITE_URL/repo/"
has "$out/nexumia.flatpakrepo" "GPGKey=$key"
has "$out/org.example.Fixture.flatpakref" "Name=org.example.Fixture"
has "$out/org.example.Fixture.flatpakref" "Branch=master"
has "$out/org.example.Fixture.flatpakref" "RuntimeRepo=https://dl.flathub.org/repo/flathub.flatpakrepo"
has "$out/org.example.Fixture.flatpakref" "GPGKey=$key"
has "$out/org.example.Fixture.Devel.flatpakref" "Title=Fixture (Nightly)"
has "$out/index.html" '<a href="org.example.Fixture.flatpakref"><b>Fixture</b></a> – Made for the tests &amp; nothing else <small>(org.example.Fixture, aarch64 x86_64)</small>'
has "$out/index.html" "$SITE_URL/nexumia.flatpakrepo"
# No secret key material in the site.
if grep -rlI "PRIVATE KEY" "$out" >/dev/null; then fail "a private key in the site"; fi

(( failed == 0 )) || exit 1
echo "test-site: passed."
