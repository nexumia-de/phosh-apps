#!/usr/bin/env bash
# scripts/build-site.sh --keep-published, as the publishing run calls it:
# an app without a usable release stays as the published site has it and
# the other apps are published. The site is one built here first, served
# on 127.0.0.1 (tests/site-server.py); the releases are copies of the
# recorded lists that each case breaks (tests/gh, tests/make-bundles.sh).
# No network. GNUPGHOME holds the key GPG_KEY_ID.
#
# Not proven here: that GitHub Pages answers as the server here does, and
# the workflow's part (the last job ends red after the deployment).
set -euo pipefail
: "${GPG_KEY_ID:?set GPG_KEY_ID}" "${GNUPGHOME:?set GNUPGHOME}"
here=$(cd "$(dirname "$0")" && pwd)
build=$here/../scripts/build-site.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/site"
"$here/site-server.py" "$tmp/site" "$tmp/port" &
server=$!
trap 'kill "$server" 2>/dev/null || true; rm -rf "$tmp"' EXIT
# The bundles of the published site and newer builds of the same apps.
"$here/make-bundles.sh" "$tmp/old" old
"$here/make-bundles.sh" "$tmp/new" new
for _ in $(seq 50); do [[ -s $tmp/port ]] && break; sleep 0.1; done
[[ -s $tmp/port ]] || { echo "the site server did not start" >&2; exit 1; }
export RETRY_PAUSE=0 no_proxy=127.0.0.1 NO_PROXY=127.0.0.1
SITE_URL=http://127.0.0.1:$(cat "$tmp/port")
export SITE_URL PATH=$here:$PATH APPS_FILE=$tmp/apps.txt GH_DATA=$tmp/data

failed=0
fail() { echo "FAILED: $*" >&2; failed=1; }

fixture=app/org.example.Fixture
devel=app/org.example.Fixture.Devel
own=app/org.example.Own
base=app/org.example.Base
# commit <out> <ref>: its commit, empty without the ref.
commit() { ostree rev-parse --repo="$1/repo" "$2" 2>/dev/null || true; }
# same <old|new> <ref>...: the built site has the commits of that build.
same() {
  local build=$1 ref want got
  shift
  for ref in "$@"; do
    want=$(commit "$tmp/all-$build" "$ref") got=$(commit "$tmp/out" "$ref")
    [[ -n $want && $got == "$want" ]] || fail "$name: $ref is not the $build build ('$got')"
  done
}
absent() {
  local ref
  for ref in "$@"; do
    [[ -z $(commit "$tmp/out" "$ref") ]] || fail "$name: $ref is published"
  done
}
# restore: every release as recorded; example/own is a good release of
# org.example.Own, which the recorded lists do not have.
restore() {
  rm -rf "$GH_DATA"
  cp -r "$here/data/github" "$GH_DATA"
  mkdir "$GH_DATA/example/own"
  echo '{"assets": [{"id": 9001, "name": "org.example.Own-x86_64.flatpak"},
    {"id": 9002, "name": "org.example.Own-aarch64.flatpak"}]}' > "$GH_DATA/example/own/latest.json"
}
for made in old new; do
  ln -s ../org.example.Own-x86_64.flatpak "$tmp/$made/assets/9001"
  ln -s ../org.example.Own-aarch64.flatpak "$tmp/$made/assets/9002"
done
# edit <file below example/> <jq filter>
edit() {
  jq "$2" "$GH_DATA/example/$1" > "$tmp/edited"
  mv "$tmp/edited" "$GH_DATA/example/$1"
}
# publishes <name> <stable apps reported, one per line>: builds the site;
# its log is $tmp/log.
publishes() {
  name=$1
  if ! "$build" --keep-published "$tmp/unusable" "" "$tmp/out" > "$tmp/log" 2>&1; then
    fail "$name: not built: $(tail -n 5 "$tmp/log")"
    return
  fi
  [[ $(cat "$tmp/unusable") == "$2" ]] || fail "$name: reported '$(cat "$tmp/unusable")', not '$2'"
  # Nothing of how the published apps were fetched stays behind.
  if grep -q 'remote' "$tmp/out/repo/config" || compgen -G "$tmp/out/repo/*.trustedkeys.gpg" >/dev/null; then
    fail "$name: the repository still has the remote"
  fi
}
says() { grep -qF -- "$1" "$tmp/log" || fail "$name: does not say '$1': $(tail -n 5 "$tmp/log")"; }
# stops <name> <text>: nothing is built that could be published.
stops() {
  name=$1
  if "$build" --keep-published "$tmp/unusable" "" "$tmp/out" > "$tmp/log" 2>&1; then
    fail "$name: the site was built"
  fi
  says "$2"
}

printf '%s\n' "example/fixture org.example.Fixture" "example/own org.example.Own" \
  "example/base org.example.Base engine" > "$APPS_FILE"
restore
GH_ASSETS=$tmp/new/assets "$build" "" "$tmp/all-new" >/dev/null 2>&1
GH_ASSETS=$tmp/old/assets "$build" "" "$tmp/all-old" >/dev/null 2>&1
for ref in $own/x86_64/master runtime/org.example.Base.Sources/aarch64/master; do
  [[ $(commit "$tmp/all-old" "$ref") != "$(commit "$tmp/all-new" "$ref")" ]] ||
    { echo "the old and the new $ref are the same build" >&2; exit 1; }
done
cp -r "$tmp/all-old/." "$tmp/site/"
export GH_ASSETS=$tmp/new/assets

publishes "nothing broken" ""
same new $fixture/{x86_64,aarch64}/master $devel/{x86_64,aarch64}/master $own/{x86_64,aarch64}/master $base/aarch64/master
if grep -Eq '^::(warning|error)::' "$tmp/log"; then fail "$name: a warning"; fi

# The window while the app's workflow replaces the nightly files.
edit fixture/tag-nightly.json '.assets = []'
publishes "an empty nightly release" ""
same old $devel/{x86_64,aarch64}/master runtime/org.example.Fixture.Devel.Sources/{x86_64,aarch64}/master
same new $fixture/{x86_64,aarch64}/master $own/{x86_64,aarch64}/master
says "::warning::org.example.Fixture: no nightly app for aarch64; the published one stays (aarch64)"
# The kept app is complete and its signature still good for the phone.
gpg --export "$GPG_KEY_ID" > "$tmp/key.gpg"
ostree init --repo="$tmp/client" --mode=bare-user-only
ostree remote add --repo="$tmp/client" --set=gpg-verify-summary=true \
  --gpg-import="$tmp/key.gpg" site "file://$tmp/out/repo" >/dev/null
ostree pull --repo="$tmp/client" site $devel/aarch64/master >/dev/null 2>"$tmp/pull.log" ||
  fail "$name: a client refuses the kept app: $(cat "$tmp/pull.log")"
[[ -f $tmp/out/org.example.Fixture.Devel.flatpakref ]] || fail "$name: no .flatpakref for the kept app"

restore
edit fixture/tag-nightly.json '.assets |= map(select(.name | contains("aarch64") | not))'
# A site address with a slash at the end is the same site.
SITE_URL=$SITE_URL/ publishes "a nightly release without aarch64" ""
same old $devel/aarch64/master runtime/org.example.Fixture.Devel.Sources/aarch64/master
same new $devel/x86_64/master

restore
rm "$GH_DATA/example/fixture/tag-nightly.json"
publishes "no nightly release" ""
absent $devel/{x86_64,aarch64}/master

echo "gh: Bad Gateway (HTTP 502)" > "$GH_DATA/example/fixture/tag-nightly.json.error"
publishes "no answer about the nightly release" ""
same old $devel/{x86_64,aarch64}/master

# A stable app: published as it was, and the run is told to end red.
restore
edit own/latest.json '.assets |= .[:1]'
publishes "a stable release without aarch64" \
  "org.example.Own: no stable app for aarch64; the published one stays (aarch64)"
same old $own/aarch64/master
same new $own/x86_64/master $fixture/{x86_64,aarch64}/master

both="org.example.Own: no stable app for x86_64; the published one stays (x86_64)
org.example.Own: no stable app for aarch64; the published one stays (aarch64)"
restore
rm "$GH_DATA/example/own/latest.json"
# GitHub Pages refuses a request of the pull now and then.
echo "503 /repo/objects/ 1" > "$tmp/site/.answer"
publishes "no stable release" "$both"
rm "$tmp/site/.answer"
same old $own/{x86_64,aarch64}/master
same new $fixture/{x86_64,aarch64}/master
says "example/own has no stable release"

restore
edit own/latest.json '.assets[1].digest = "sha256:0"'
publishes "a download that is not the uploaded file" "$both"
same old $own/{x86_64,aarch64}/master

restore
edit base/tag-engine.json '.assets |= map(select(.name | contains("sources")))'
publishes "a release <tag> with only the sources" \
  "org.example.Base: no app in release engine; the published one stays (aarch64)"
same old $base/aarch64/master runtime/org.example.Base.Sources/aarch64/master

# An app the site does not have: the others are published without it.
restore
echo "example/unreleased org.example.Unreleased app-v*" >> "$APPS_FILE"
publishes "a new app without a release" \
  "org.example.Unreleased: no stable app for x86_64; none is published either, left out
org.example.Unreleased: no stable app for aarch64; none is published either, left out"
same new $fixture/{x86_64,aarch64}/master $own/{x86_64,aarch64}/master
sed -i '$d' "$APPS_FILE"

# Whether the site has the app is not known: publishing could remove the
# last good build, so nothing is.
rm "$GH_DATA/example/own/latest.json"
for rule in "503 /repo/refs/heads/app/" "301 /repo/refs/heads/app/" "500 /" "404 /" "503 /repo/objects/"; do
  echo "$rule" > "$tmp/site/.answer"
  stops "the site answers $rule" "cannot be kept; nothing is published"
  rm "$tmp/site/.answer"
done
# Only what this key signed is taken over.
other=$(mktemp -d /tmp/gnupg.XXXXXX)
gpg --homedir "$other" --batch --passphrase '' --quick-gen-key \
  'phosh-apps other <other@invalid>' ed25519 sign 1d 2>/dev/null
other_id=$(gpg --homedir "$other" --list-secret-keys --with-colons | awk -F: '/^fpr/ {print $10; exit}')
GNUPGHOME=$other GPG_KEY_ID=$other_id stops "a site signed with another key" \
  "cannot be kept; nothing is published"
gpgconf --homedir "$other" --kill all || true
rm -rf "$other"

# Another app's bundle is no release gone missing: it still stops the run.
restore
echo "example/foreign org.example.Own" > "$APPS_FILE"
stops "another line's app" "may not publish from stable"

(( failed == 0 )) || exit 1
echo "test-keep-published: passed."
