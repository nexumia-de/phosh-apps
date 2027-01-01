#!/usr/bin/env bash
# scripts/check-new-apps.sh: only the lines a change adds to apps.txt are
# checked against the releases, and a line that would stop the publishing
# run fails, also one whose app the site has already. Against recorded
# release lists, bundles made on the spot (tests/gh,
# tests/make-bundles.sh) and a site in a directory; no network.
# GNUPGHOME holds the key GPG_KEY_ID.
set -euo pipefail
: "${GPG_KEY_ID:?set GPG_KEY_ID}" "${GNUPGHOME:?set GNUPGHOME}"
here=$(cd "$(dirname "$0")" && pwd)
check=$here/../scripts/check-new-apps.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$here/make-bundles.sh" "$tmp/made"
export PATH=$here:$PATH GH_ASSETS=$tmp/made/assets APPS_FILE=$tmp/apps.txt
# The published site: an archive repository serves a file per ref. It
# has no app at first.
mkdir -p "$tmp/site/repo/refs/heads"
touch "$tmp/site/repo/config"
export SITE_URL=file://$tmp/site/

failed=0
fail() { echo "FAILED: $*" >&2; failed=1; }
# passes <name> <text in the output>; refuses <name> <text in the output>
passes() {
  local output
  output=$("$check" "$tmp/base.txt" 2>&1) || { fail "$1: refused: $output"; return; }
  [[ $output == *"$2"* ]] || fail "$1: said '$output', not '$2'"
}
refuses() {
  local output
  if output=$("$check" "$tmp/base.txt" 2>&1); then fail "$1: passed"; return; fi
  [[ $output == *"$2"* ]] || fail "$1: said '$output', not '$2'"
}

# The base has an app whose release is broken: it is not asked.
printf '# apps\nexample/unreleased\nexample/partial\n' > "$tmp/base.txt"
cp "$tmp/base.txt" "$APPS_FILE"
passes "nothing new" "no new or changed line"
echo "# a comment more" >> "$APPS_FILE"
passes "only a comment" "no new or changed line"

echo "example/fixture" >> "$APPS_FILE"
passes "a good new app" "check-new-apps: passed."
cp "$tmp/base.txt" "$APPS_FILE"; echo "example/base engine" >> "$APPS_FILE"
passes "a good release <tag>" "check-new-apps: passed."

# What stopped the publishing run after a merge.
new() { cp "$tmp/base.txt" "$APPS_FILE"; echo "$1" >> "$APPS_FILE"; }
new "example/fixtrue"
refuses "mistyped repository" "example/fixtrue has no stable release"
sed -i 's|^example/partial$|example/partial v1.0.0|' "$tmp/base.txt"
new "example/partial"
refuses "release without aarch64" "example/partial: no stable app for aarch64"
new "example/develonly"
refuses "only the nightly app in the stable release" "example/develonly: no stable app for x86_64"
new "example/base motor"
refuses "missing tag" "example/base has no release motor"
new "example/several one-v"
refuses "forgotten *" "example/several has no release one-v"
new "example/fixture #comment"
refuses "comment glued to the line" "example/fixture has no release #comment"
sed -i 's|^example/unreleased$|example/unreleased old|' "$tmp/base.txt"
new "example/unreleased"
refuses "app without a first release" "example/unreleased has no stable release"

# The site has the app of example/fixture already.
for arch in x86_64 aarch64; do
  mkdir -p "$tmp/site/repo/refs/heads/app/org.example.Fixture/$arch"
  touch "$tmp/site/repo/refs/heads/app/org.example.Fixture/$arch/master"
done
printf 'example/unreleased\nexample/fixture\n' > "$tmp/base.txt"
# example/moved has the same app: with the old line kept, the publishing
# run would import it twice.
new "example/moved"
refuses "an app that a line from before brings" \
  "app/org.example.Fixture/x86_64/master is already published"
new "Example/Fixture"
refuses "the same repository in another spelling" "is already published"
# The old line goes, the new one comes: the app moved.
printf 'example/unreleased\nexample/moved\n' > "$APPS_FILE"
passes "a clean move" "Taken as a move"
passes "a clean move" "check-new-apps: passed."
# Without the site nothing is compared, and the run says so.
new "example/moved"
SITE_URL=file://$tmp/nowhere passes "site out of reach" "cannot be reached"
SITE_URL='' passes "no site" "SITE_URL is not set"
GITHUB_ACTIONS=true SITE_URL=file://$tmp/nowhere passes "site out of reach, in Actions" "::warning::the published site"

(( failed == 0 )) || exit 1
echo "test-new-apps: passed."
