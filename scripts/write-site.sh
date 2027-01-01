#!/usr/bin/env bash
# Writes the files around the ostree repository OUT/repo that make OUT a
# site: the remote file, one .flatpakref per app (opening it in GNOME
# Software installs the app and adds the remote) and the index page.
#
#   SITE_URL=https://flatpak.nexumia.de GPG_KEY_ID=<fingerprint> \
#     scripts/write-site.sh OUT
#
# Only the public key is read from GNUPGHOME and written into the files.
set -euo pipefail

if (( $# != 1 )); then
  echo "usage: write-site.sh OUT" >&2
  exit 2
fi
: "${SITE_URL:?set SITE_URL}" "${GPG_KEY_ID:?set GPG_KEY_ID}"
SITE_URL=${SITE_URL%/}
out=$1
# shellcheck source=scripts/site-config.sh
. "$(dirname "$0")/site-config.sh"

gpgkey=$(gpg --export "$GPG_KEY_ID" | base64 -w0)
cat > "$out/$REMOTE.flatpakrepo" <<EOR
[Flatpak Repo]
Title=$TITLE
Url=$SITE_URL/repo/
Homepage=$SITE_URL/
Comment=Phosh apps from nexumia.de
GPGKey=$gpgkey
EOR

all_refs=$(ostree refs --repo="$out/repo")
apps=$(sed -n 's|^app/\([^/]*\)/.*|\1|p' <<<"$all_refs" | sort -u)
rows=""
for id in $apps; do
  # From the list, not from a pipe: grep -m1 leaves at the first match,
  # and under pipefail a writer that is cut off fails the script.
  ref=$(grep -m1 "^app/$id/" <<<"$all_refs")
  # Base apps without metainfo (the ATL engine) are installed by id, not
  # from the page or GNOME Software.
  meta=$(ostree cat --repo="$out/repo" "$ref" "/files/share/metainfo/$id.metainfo.xml" 2>/dev/null) ||
    { echo "$id has no metainfo; not listed on the page"; continue; }
  # The name twice: for the key file .flatpakref, where a backslash is
  # the escape character, and like the summary for HTML.
  IFS=$'\x1f' read -r title name summary <<<"$(python3 -c '
import html, sys, xml.etree.ElementTree as ET
r = ET.fromstring(sys.stdin.read())
name, summary = (" ".join(r.findtext(tag).split()) for tag in ("name", "summary"))
print(name.replace("\\", "\\\\"), html.escape(name), html.escape(summary), sep="\x1f")' <<<"$meta")"
  arches=$(ostree refs --repo="$out/repo" | sed -n "s|^app/$id/\([^/]*\)/.*|\1|p" | paste -sd ' ')
  cat > "$out/$id.flatpakref" <<EOR
[Flatpak Ref]
Name=$id
Branch=master
Title=$title
Url=$SITE_URL/repo/
Homepage=$SITE_URL/
IsRuntime=false
SuggestRemoteName=$REMOTE
RuntimeRepo=$FLATHUB
GPGKey=$gpgkey
EOR
  rows+="<li><a href=\"$id.flatpakref\"><b>$name</b></a> – $summary <small>($id, $arches)</small></li>"
done

cat > "$out/index.html" <<EOR
<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$TITLE</title>
<style>body{font-family:sans-serif;max-width:40rem;margin:1rem auto;padding:0 1rem;line-height:1.5}
code,pre{background:#eee;padding:.1rem .3rem;overflow-x:auto}pre{padding:.5rem}</style>
</head><body>
<h1>$TITLE</h1>
<p>Tap an app to install it with GNOME Software, or add the whole
repository once with <a href="$REMOTE.flatpakrepo">$REMOTE.flatpakrepo</a>.
Apps use the GNOME runtime from Flathub.</p>
<ul>$rows</ul>
<pre>flatpak remote-add --user --if-not-exists flathub $FLATHUB
flatpak remote-add --user --if-not-exists $REMOTE $SITE_URL/$REMOTE.flatpakrepo</pre>
<p>The apps are free for everyone. If you want to support their
development, you can do so on <a href="$SUPPORT_URL">Liberapay</a>.</p>
</body></html>
EOR
echo "Site in $out"
