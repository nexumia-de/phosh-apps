#!/usr/bin/env bash
# scripts/check-new-apps.sh: only the lines a change adds to apps.txt are
# checked against the releases, and a line that would stop the publishing
# run fails. Against recorded release lists and bundles made on the spot
# (tests/gh, tests/make-bundles.sh); no network. An app id on two lines:
# tests/test-fetch.sh.
# GNUPGHOME holds the key GPG_KEY_ID.
set -euo pipefail
: "${GPG_KEY_ID:?set GPG_KEY_ID}" "${GNUPGHOME:?set GNUPGHOME}"
here=$(cd "$(dirname "$0")" && pwd)
check=$here/../scripts/check-new-apps.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$here/make-bundles.sh" "$tmp/made"
export PATH=$here:$PATH GH_ASSETS=$tmp/made/assets APPS_FILE=$tmp/apps.txt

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
printf '# apps\nexample/unreleased org.example.Unreleased\nexample/partial org.example.Own\n' > "$tmp/base.txt"
cp "$tmp/base.txt" "$APPS_FILE"
passes "nothing new" "no new or changed line"
echo "# a comment more" >> "$APPS_FILE"
passes "only a comment" "no new or changed line"

echo "example/fixture org.example.Fixture" >> "$APPS_FILE"
passes "a good new app" "check-new-apps: passed."
cp "$tmp/base.txt" "$APPS_FILE"; echo "example/base org.example.Base engine" >> "$APPS_FILE"
passes "a good release <tag>" "check-new-apps: passed."

# What stopped the publishing run after a merge.
new() { cp "$tmp/base.txt" "$APPS_FILE"; echo "$1" >> "$APPS_FILE"; }
new "example/fixtrue org.example.Fixture"
refuses "mistyped repository" "example/fixtrue has no stable release"
sed -i 's|^example/partial org.example.Own$|example/partial org.example.Own v1.0.0|' "$tmp/base.txt"
new "example/partial org.example.Own"
refuses "release without aarch64" "org.example.Own: no stable app for aarch64"
new "example/develonly org.example.Fixture"
refuses "the nightly app in the stable release" "carries app/org.example.Fixture.Devel/x86_64/master"
new "example/foreign org.example.Own"
refuses "a bundle with another app" "carries app/org.example.Fixture/x86_64/master"
new "example/fixture org.example.Fixtrue"
refuses "mistyped app id" "the line of org.example.Fixtrue in apps.txt may not publish"
new "example/fixture"
refuses "no app id" "example/fixture: '' is not an app id"
new "example/halfnightly org.example.Fixture"
passes "a nightly app without aarch64" "::warning::org.example.Fixture: no nightly app for aarch64"
new "example/base org.example.Base motor"
refuses "missing tag" "example/base has no release motor"
new "example/several org.example.One one-v"
refuses "forgotten *" "example/several has no release one-v"
new "example/fixture org.example.Fixture #comment"
refuses "comment glued to the line" "example/fixture has no release #comment"
sed -i 's|^example/unreleased org.example.Unreleased$|example/unreleased org.example.Unreleased old|' "$tmp/base.txt"
new "example/unreleased org.example.Unreleased"
refuses "app without a first release" "example/unreleased has no stable release"

# An app that moves: the old line goes, the new one is checked.
printf 'example/unreleased org.example.Unreleased\nexample/fixture org.example.Fixture\n' > "$tmp/base.txt"
printf 'example/unreleased org.example.Unreleased\nexample/moved org.example.Fixture\n' > "$APPS_FILE"
passes "an app that moves" "check-new-apps: passed."

(( failed == 0 )) || exit 1
echo "test-new-apps: passed."
