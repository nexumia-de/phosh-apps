#!/usr/bin/env bash
# Which bundles scripts/fetch-bundles.sh takes for each kind of line in
# apps.txt, against recorded release lists instead of GitHub (tests/gh):
# the contract with the apps' Flatpak workflow (phosh-toolkit
# docs/app-repository.md, "Contract"). No network.
#
# nexumia-de/cirro is Cirro's real list, recorded on 2027-01-01 and cut
# down to the fields that are read; example/* are written by hand after
# it, for the cases Cirro does not have (drafts, a release candidate
# newer than the stable release, several apps in one repository whose
# list is not in the order of publication, more than one page).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
fetch=$here/../scripts/fetch-bundles.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH=$here:$PATH APPS_FILE=$tmp/apps.txt

failed=0
fail() { echo "FAILED: $*" >&2; failed=1; }

# expect <name> <expected file list>: the tree fetch wrote.
expect() {
  local name=$1 want=$2 got
  got=$(cd "$tmp/$name" && find . -type f | sort)
  [[ $got == "$want" ]] || fail "$name: got"$'\n'"$got"$'\n'"want"$'\n'"$want"
}
# refuses <name> <text in the message> <command...>
refuses() {
  local name=$1 text=$2 output
  shift 2
  if output=$("$@" 2>&1); then fail "$name: passed"; return; fi
  [[ $output == *"$text"* ]] || fail "$name: said '$output', not '$text'"
}

cat > "$APPS_FILE" <<'EOF'
# A comment and an empty line are skipped.

nexumia-de/cirro de.nexumia.Cirro
example/base org.example.Base engine
example/several org.example.One one-v*
example/several org.example.Two two-v*
EOF
"$fetch" --check >/dev/null
"$fetch" "$tmp/all"
expect all "./de.nexumia.Cirro/nightly/de.nexumia.Cirro.Devel-aarch64.flatpak
./de.nexumia.Cirro/nightly/de.nexumia.Cirro.Devel-sources-aarch64.flatpak
./de.nexumia.Cirro/nightly/de.nexumia.Cirro.Devel-sources-x86_64.flatpak
./de.nexumia.Cirro/nightly/de.nexumia.Cirro.Devel-x86_64.flatpak
./de.nexumia.Cirro/stable/de.nexumia.Cirro-aarch64.flatpak
./de.nexumia.Cirro/stable/de.nexumia.Cirro-sources-aarch64.flatpak
./de.nexumia.Cirro/stable/de.nexumia.Cirro-sources-x86_64.flatpak
./de.nexumia.Cirro/stable/de.nexumia.Cirro-x86_64.flatpak
./org.example.Base/engine/org.example.Base-aarch64.flatpak
./org.example.Base/engine/org.example.Base-sources-aarch64.flatpak
./org.example.One/nightly/org.example.One.Devel-aarch64.flatpak
./org.example.One/nightly/org.example.One.Devel-x86_64.flatpak
./org.example.One/stable/org.example.One-aarch64.flatpak
./org.example.One/stable/org.example.One-x86_64.flatpak
./org.example.Two/stable/org.example.Two-aarch64.flatpak
./org.example.Two/stable/org.example.Two-x86_64.flatpak"
# The asset is the one of that id (the stand-in writes the id).
[[ $(cat "$tmp/all/org.example.One/stable/org.example.One-x86_64.flatpak") == "asset 101" ]] ||
  fail "one-v*: not the bundle of one-v0.2.1"

# The list of example/several has one-v0.2.0 before one-v0.2.1: the
# newest by publication date is taken, not the first that matches.

# A release list of more than one page: 100 releases of another app on
# the first, the one that is looked for on the second.
export GH_DATA=$tmp/data
mkdir -p "$GH_DATA/example"
cp -r "$here/data/github/example/several" "$GH_DATA/example/paged"
jq -n '[range(100) | {tag_name: "other-v0.0.\(.)", draft: false, prerelease: false,
  published_at: "2026-11-01T10:00:00Z"}]' > "$GH_DATA/example/paged/releases-page-1.json"
cp "$here/data/github/example/several/releases-page-1.json" \
  "$GH_DATA/example/paged/releases-page-2.json"
echo "example/paged org.example.One one-v*" > "$APPS_FILE"
"$fetch" "$tmp/paged"
[[ $(cat "$tmp/paged/org.example.One/stable/org.example.One-x86_64.flatpak") == "asset 101" ]] ||
  fail "a release on the second page is not found"

# A file is compared with the digest GitHub has for it, where it has one.
digest=$(echo "asset 101" | sha256sum | cut -d ' ' -f 1)
release=$GH_DATA/example/paged/tag-one-v0.2.1.json
# with_digest <digest>: GitHub's answer with it on the first bundle.
with_digest() {
  jq --arg digest "$1" '.assets[0].digest = $digest' \
    "$here/data/github/example/several/tag-one-v0.2.1.json" > "$release"
}
with_digest "sha256:$digest"
output=$("$fetch" "$tmp/same" 2>&1) || fail "the right digest: $output"
[[ $output != *"no sha256 digest for org.example.One-x86_64.flatpak"* ]] ||
  fail "the right digest: taken unchecked"
[[ $output == *"no sha256 digest for org.example.One-aarch64.flatpak; taken unchecked"* ]] ||
  fail "no digest: said '$output'"
with_digest "sha256:${digest//[0-4]/5}"
refuses "another digest" "org.example.One-x86_64.flatpak is not the uploaded file" "$fetch" "$tmp/changed"
unset GH_DATA

# An app without its release fails the run, whatever the line.
echo "example/unreleased org.example.App" > "$APPS_FILE"
refuses "no latest release" "has no stable release" "$fetch" "$tmp/none"
echo "example/unreleased org.example.App app-v*" > "$APPS_FILE"
refuses "no matching release" "has no stable release app-v*" "$fetch" "$tmp/none"
echo "example/base org.example.Base missing" > "$APPS_FILE"
refuses "no such tag" "has no release missing" "$fetch" "$tmp/none"
echo "example/several org.example.One three-v*" > "$APPS_FILE"
refuses "no release of that app" "has no stable release three-v*" "$fetch" "$tmp/none"

# Lines apps.txt must not have.
echo "cirro de.nexumia.Cirro" > "$APPS_FILE"
refuses "no owner" "is not owner/repo" "$fetch" --check
echo "example/several org.example.One v*" > "$APPS_FILE"
refuses "pattern without prefix" "must be <prefix>v*" "$fetch" --check
echo "example/several org.example.One one-*" > "$APPS_FILE"
refuses "pattern without v" "must be <prefix>v*" "$fetch" --check
echo "example/base org.example.Base engine more" > "$APPS_FILE"
refuses "three words" "more than a repository, an app id and a tag" "$fetch" --check
printf 'example/base org.example.Base engine\nexample/base org.example.Other engine\n' > "$APPS_FILE"
refuses "twice" "listed twice" "$fetch" --check
printf 'example/base org.example.Base engine\nExample/Base org.example.Other engine\n' > "$APPS_FILE"
refuses "twice in another spelling" "listed twice" "$fetch" --check
# One app, one line: two would publish the same id.
printf 'example/one org.example.App\nexample/two org.example.App\n' > "$APPS_FILE"
refuses "one app on two lines" "org.example.App is listed twice" "$fetch" --check
refuses "one app on two lines, download" "org.example.App is listed twice" "$fetch" "$tmp/none"
printf 'example/base org.example.Base\nExample/Base org.example.Base engine\n' > "$APPS_FILE"
refuses "one app from two releases of a repository" "org.example.Base is listed twice" "$fetch" --check
echo "example/one" > "$APPS_FILE"
refuses "no app id" "example/one: '' is not an app id" "$fetch" --check
echo "example/several one-v*" > "$APPS_FILE"
refuses "a tag instead of the app id" "'one-v*' is not an app id" "$fetch" --check
echo "example/one ../../org.example.App" > "$APPS_FILE"
refuses "a path instead of an app id" "is not an app id" "$fetch" --check
for id in org.example.App.Devel org.example.App.Sources; do
  echo "example/one $id" > "$APPS_FILE"
  refuses "$id" "give the id of the stable app" "$fetch" --check
done
: > "$APPS_FILE"
refuses "empty" "lists no app" "$fetch" --check
# A list without an app, or none at all, downloads nothing.
if "$fetch" "$tmp/empty" 2>/dev/null; then fail "an empty apps.txt: fetched"; fi
rm "$APPS_FILE"
refuses "no apps.txt" "No such file" "$fetch" "$tmp/empty"
refuses "no apps.txt, --check" "No such file" "$fetch" --check

(( failed == 0 )) || exit 1
echo "test-fetch: passed."
