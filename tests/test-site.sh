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

# refuses <name> <text> <line of apps.txt>...: the whole build fails.
refuses() {
  local name=$1 text=$2 output
  shift 2
  printf '%s\n' "$@" > "$APPS_FILE"
  if output=$("$build" "" "$tmp/refused" 2>&1); then
    fail "$name: the site was built"
  elif [[ $output != *"$text"* ]]; then
    fail "$name: $(tail -n 5 <<<"$output")"
  fi
}
fixture="example/fixture org.example.Fixture"
refuses "a stable release without aarch64" \
  "org.example.Own: no stable app for aarch64" "$fixture" "example/partial org.example.Own"
refuses "a release <tag> with only the sources" \
  "org.example.Base: no app in release engine" "$fixture" "example/sourcesonly org.example.Base engine"
refuses "an app without a release" \
  "example/unreleased has no stable release" "$fixture" "example/unreleased org.example.Unreleased"

# A line publishes its own app and nothing else: a bundle with the id of
# another line's app would be signed and delivered as its update.
refuses "another line's app in a stable release" \
  "org.example.Own/stable/org.example.Own-extra.flatpak: carries app/org.example.Fixture/x86_64/master, which the line of org.example.Own in apps.txt may not publish from stable" \
  "$fixture" "example/foreign org.example.Own"
refuses "another line's app in a nightly release" \
  "org.example.Own/nightly/org.example.Own-extra.flatpak: carries app/org.example.Fixture/x86_64/master" \
  "$fixture" "example/foreignnightly org.example.Own"
refuses "an app no line has" \
  "carries app/org.example.Fixture/x86_64/master" "example/foreign org.example.Own"
refuses "the stable app in the nightly release" \
  "carries app/org.example.Fixture/x86_64/master, which the line of org.example.Fixture in apps.txt may not publish from nightly" \
  "example/stablenightly org.example.Fixture"
refuses "the nightly app in the stable release" \
  "carries app/org.example.Fixture.Devel/x86_64/master, which the line of org.example.Fixture in apps.txt may not publish from stable" \
  "example/develonly org.example.Fixture"
refuses "foreign sources" \
  "carries runtime/org.example.Base.Sources/aarch64/master" \
  "example/sourcesonly org.example.Own engine"
refuses "two builds of one app in a release" \
  "another bundle has a different app/org.example.Fixture/x86_64/master" \
  "example/twobuilds org.example.Fixture"

# A nightly app without an architecture is published, with a warning.
echo "example/halfnightly org.example.Fixture" > "$APPS_FILE"
if "$build" "" "$tmp/half" > "$tmp/half.log" 2>&1; then
  has "$tmp/half.log" "::warning::org.example.Fixture: no nightly app for aarch64"
else
  fail "a nightly release without aarch64: $(tail -n 5 "$tmp/half.log")"
fi

# An app with its nightly app, and a base app without metainfo from a
# release <tag>.
printf '%s\n' "$fixture" "example/base org.example.Base engine" > "$APPS_FILE"
"$build" "" "$out" > "$tmp/build.log" 2>&1 || { tail -n 30 "$tmp/build.log" >&2; exit 1; }
tail -n 1 "$tmp/build.log"

refs=$(ostree refs --repo="$out/repo" | grep '^app/' | sort)
want="app/org.example.Base/aarch64/master
app/org.example.Fixture.Devel/aarch64/master
app/org.example.Fixture.Devel/x86_64/master
app/org.example.Fixture/aarch64/master
app/org.example.Fixture/x86_64/master"
[[ $refs == "$want" ]] || fail "refs: $refs"
# The sources are published too, the nightly app's under its own id.
sources=$(ostree refs --repo="$out/repo" | grep '^runtime/' | sort)
want="runtime/org.example.Base.Sources/aarch64/master
runtime/org.example.Fixture.Devel.Sources/aarch64/master
runtime/org.example.Fixture.Devel.Sources/x86_64/master
runtime/org.example.Fixture.Sources/aarch64/master
runtime/org.example.Fixture.Sources/x86_64/master"
[[ $sources == "$want" ]] || fail "sources: $sources"
if grep -q '^::warning::' "$tmp/build.log"; then fail "a warning for a complete site"; fi
# One file per ref: what scripts/keep-published.sh asks the published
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
# A key file, not HTML; the backslash is its escape character.
has "$out/org.example.Fixture.Devel.flatpakref" 'Title=Fixture & C\\D (Nightly)'
has "$out/index.html" '<b>Fixture &amp; C\D (Nightly)</b>'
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
