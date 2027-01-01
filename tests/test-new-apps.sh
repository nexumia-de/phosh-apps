#!/usr/bin/env bash
# scripts/check-new-apps.sh: only the lines a change adds to apps.txt are
# checked against the releases, and a line that would stop the publishing
# run fails, also one whose app the site has already. Against recorded
# release lists, bundles made on the spot (tests/gh,
# tests/make-bundles.sh) and a site on 127.0.0.1 (tests/site-server.py);
# no network.
# GNUPGHOME holds the key GPG_KEY_ID.
set -euo pipefail
: "${GPG_KEY_ID:?set GPG_KEY_ID}" "${GNUPGHOME:?set GNUPGHOME}"
here=$(cd "$(dirname "$0")" && pwd)
check=$here/../scripts/check-new-apps.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
"$here/make-bundles.sh" "$tmp/made"
export PATH=$here:$PATH GH_ASSETS=$tmp/made/assets APPS_FILE=$tmp/apps.txt
# The published site (tests/site-server.py): an archive repository
# serves a file per ref. It has no app at first, only what every
# published repository has.
mkdir -p "$tmp/site/repo/refs/heads/appstream2"
touch "$tmp/site/repo/refs/heads/appstream2/x86_64"
"$here/site-server.py" "$tmp/site" "$tmp/port" &
server=$!
trap 'kill "$server" 2>/dev/null || true; rm -rf "$tmp"' EXIT
for _ in $(seq 50); do [[ -s $tmp/port ]] && break; sleep 0.1; done
[[ -s $tmp/port ]] || { echo "the site server did not start" >&2; exit 1; }
export no_proxy=127.0.0.1 NO_PROXY=127.0.0.1
site=http://127.0.0.1:$(cat "$tmp/port")
export SITE_URL=$site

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

# A good line is compared and the site has nothing against it: no note.
cp "$tmp/base.txt" "$APPS_FILE"; echo "example/fixture org.example.Fixture" >> "$APPS_FILE"
output=$("$check" "$tmp/base.txt" 2>&1) || fail "a site that answers: refused: $output"
[[ $output != *"not compared"* ]] || fail "a site that answers: said it was not compared"

# The site has the app of example/fixture already.
for arch in x86_64 aarch64; do
  mkdir -p "$tmp/site/repo/refs/heads/app/org.example.Fixture/$arch"
  touch "$tmp/site/repo/refs/heads/app/org.example.Fixture/$arch/master"
done
printf 'example/unreleased org.example.Unreleased\nexample/fixture org.example.Fixture\n' > "$tmp/base.txt"
# example/moved has the same app: with the old line kept, the publishing
# run would import it twice.
new "example/moved org.example.Fixture"
refuses "an app that a line from before brings" \
  "app/org.example.Fixture/x86_64/master is already published"
refuses "an app that a line from before brings" "the site is older than apps.txt"
# A site address with a slash at the end is the same site.
SITE_URL=$site/ refuses "a site address with a slash at the end" "is already published"
new "Example/Fixture org.example.Fixture"
refuses "the same repository in another spelling" "is already published"
# The old line goes, the new one comes: the app moved.
printf 'example/unreleased org.example.Unreleased\nexample/moved org.example.Fixture\n' > "$APPS_FILE"
passes "a clean move" "Taken as a move"
passes "a clean move" "check-new-apps: passed."

# Whatever is not a clear yes or no: nothing is compared, and the run
# says so, with the reason.
new "example/moved org.example.Fixture"
# answers <name> <status> <path prefix> <text in the note>
answers() {
  echo "$2 $3" > "$tmp/site/.answer"
  passes "$1" "does not answer as expected ($4"
  passes "$1" "not compared with the apps that are published already"
  rm "$tmp/site/.answer"
}
answers "the server fails for the refs" 503 /repo/refs/heads/app/ "HTTP 503 for repo/refs/heads/app/org.example.Fixture/"
answers "the refs are refused" 403 /repo/refs/heads/app/ "HTTP 403"
answers "too many requests" 429 /repo/refs/heads/app/ "HTTP 429"
answers "a redirect is not a yes" 301 /repo/ "HTTP 301 for repo/refs/heads/appstream2/x86_64"
answers "the whole site fails" 500 / "HTTP 500"
# A clash that is proven stays one, whichever other ref gets no answer:
# the site has the app for both architectures, one of them fails.
for arch in aarch64 x86_64; do
  echo "503 /repo/refs/heads/app/org.example.Fixture/$arch/" > "$tmp/site/.answer"
  refuses "a clash, and no answer for $arch" "is already published"
  rm "$tmp/site/.answer"
done
# With a move, both is said: what was taken as a move and what was not
# compared.
printf 'example/unreleased org.example.Unreleased\nexample/moved org.example.Fixture\n' > "$APPS_FILE"
echo "503 /repo/refs/heads/app/org.example.Fixture/x86_64/" > "$tmp/site/.answer"
passes "a move, and no answer for x86_64" "Taken as a move"
passes "a move, and no answer for x86_64" "does not answer as expected (HTTP 503"
rm "$tmp/site/.answer"
new "example/moved org.example.Fixture"
# curl that dies without a word (killed, no room for its message).
mkdir -p "$tmp/silent"
printf '#!/bin/sh\nexit 7\n' > "$tmp/silent/curl"
chmod +x "$tmp/silent/curl"
PATH=$tmp/silent:$PATH passes "curl fails without a message" \
  "does not answer as expected (curl gave no reason): not compared"
# The same for the refs only: the first request is answered.
cat > "$tmp/silent/curl" <<EOF
#!/bin/sh
case "\$*" in *appstream2*) exec $(command -v curl) "\$@" ;; esac
exit 7
EOF
PATH=$tmp/silent:$PATH passes "curl fails without a message for the refs" \
  "does not answer as expected (curl gave no reason): not compared"
# Another layout: a site without the ref every repository has.
mv "$tmp/site/repo/refs/heads/appstream2" "$tmp/site/repo/refs/heads/appstream-away"
passes "a site laid out differently" "does not answer as expected (no repo/refs/heads/appstream2/x86_64)"
mv "$tmp/site/repo/refs/heads/appstream-away" "$tmp/site/repo/refs/heads/appstream2"
refuses "the site as before, again" "is already published"
SITE_URL=http://127.0.0.1:9 passes "site out of reach" "does not answer as expected (curl:"
SITE_URL=file://$tmp/site passes "a directory instead of a site" "does not answer as expected"
SITE_URL='' passes "no site" "SITE_URL is not set"
GITHUB_ACTIONS=true SITE_URL=http://127.0.0.1:9 passes "site out of reach, in Actions" "::warning::the published site"

(( failed == 0 )) || exit 1
echo "test-new-apps: passed."
