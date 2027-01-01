#!/usr/bin/env bash
# scripts/build-site.sh as the publishing run calls it, without a bundle
# directory: it downloads (from tests/gh, which serves recorded release
# lists and the bundles of tests/make-bundles.sh), imports, signs and
# writes the site. No network. GNUPGHOME holds the key GPG_KEY_ID
# (scripts/check.sh makes a throwaway one).
#
# Usage: test-site.sh OUT        the site stays in OUT
set -euo pipefail
(( $# == 1 )) || { echo "usage: test-site.sh OUT" >&2; exit 2; }
: "${GPG_KEY_ID:?set GPG_KEY_ID}" "${GNUPGHOME:?set GNUPGHOME}"
here=$(cd "$(dirname "$0")" && pwd)
build=$here/../scripts/build-site.sh
out=$1
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export SITE_URL=${SITE_URL:-https://flatpak.example.org}
# As write-site.sh writes it.
url=${SITE_URL%/}

failed=0
fail() { echo "FAILED: $*" >&2; failed=1; }
has() { grep -qF -- "$2" "$1" || fail "$1 lacks: $2"; }

"$here/make-bundles.sh" "$tmp/made"
export PATH=$here:$PATH GH_ASSETS=$tmp/made/assets APPS_FILE=$tmp/apps.txt

# refuses <name> <text> <line of apps.txt>: the whole build fails.
refuses() {
  local output
  printf 'example/fixture\n%s\n' "$3" > "$APPS_FILE"
  if output=$("$build" "" "$tmp/refused" 2>&1); then
    fail "$1: the site was built"
  elif [[ $output != *"$2"* ]]; then
    fail "$1: $(tail -n 5 <<<"$output")"
  fi
}
refuses "a stable release without aarch64" \
  "example/partial: no stable app for aarch64" "example/partial"
refuses "a stable release with only the nightly app" \
  "example/develonly: no stable app for x86_64" "example/develonly"
refuses "a release <tag> without an app" \
  "example/develonly: no app in release engine" "example/develonly engine"
refuses "an app without a release" \
  "example/unreleased has no stable release" "example/unreleased"

# An app with its nightly app, and a base app without metainfo from a
# release <tag>.
printf 'example/fixture\nexample/base engine\n' > "$APPS_FILE"
"$build" "" "$out" > "$tmp/build.log" 2>&1 || { tail -n 30 "$tmp/build.log" >&2; exit 1; }
tail -n 1 "$tmp/build.log"

refs=$(ostree refs --repo="$out/repo" | grep '^app/' | sort)
want="app/org.example.Base/aarch64/master
app/org.example.Fixture.Devel/aarch64/master
app/org.example.Fixture.Devel/x86_64/master
app/org.example.Fixture/aarch64/master
app/org.example.Fixture/x86_64/master"
[[ $refs == "$want" ]] || fail "refs: $refs"
# One file per ref: what scripts/check-new-apps.sh asks the published
# site for.
for ref in $refs appstream2/x86_64; do
  [[ -f $out/repo/refs/heads/$ref ]] || fail "no file repo/refs/heads/$ref"
done
# What GNOME Software reads: written by flatpak build-update-repo.
all=$(ostree refs --repo="$out/repo")
for arch in x86_64 aarch64; do
  grep -qx "appstream2/$arch" <<<"$all" ||
    fail "no appstream2/$arch: the repository was not updated"
done
[[ -s $out/repo/summary && -s $out/repo/summary.sig ]] || fail "no signed summary"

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
has "$out/nexumia.flatpakrepo" "Url=$url/repo/"
has "$out/nexumia.flatpakrepo" "GPGKey=$key"
has "$out/org.example.Fixture.flatpakref" "Name=org.example.Fixture"
has "$out/org.example.Fixture.flatpakref" "Branch=master"
has "$out/org.example.Fixture.flatpakref" "Url=$url/repo/"
has "$out/org.example.Fixture.flatpakref" "RuntimeRepo=https://dl.flathub.org/repo/flathub.flatpakrepo"
has "$out/org.example.Fixture.flatpakref" "GPGKey=$key"
has "$out/org.example.Fixture.Devel.flatpakref" "Title=Fixture (Nightly)"
has "$out/index.html" '<a href="org.example.Fixture.flatpakref"><b>Fixture</b></a> – Made for the tests &amp; nothing else <small>(org.example.Fixture, aarch64 x86_64)</small>'
has "$out/index.html" "$url/nexumia.flatpakrepo"
# The base app is in the repository, not on the page.
has "$tmp/build.log" "org.example.Base has no metainfo; not listed on the page"
[[ ! -e $out/org.example.Base.flatpakref ]] || fail "a .flatpakref for the app without metainfo"
if grep -q "org.example.Base" "$out/index.html"; then fail "the app without metainfo is on the page"; fi
# No secret key material in the site.
if grep -rlI "PRIVATE KEY" "$out" >/dev/null; then fail "a private key in the site"; fi

(( failed == 0 )) || exit 1
echo "test-site: passed."
