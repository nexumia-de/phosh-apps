#!/usr/bin/env bash
# Makes small Flatpak bundles of invented apps for the tests, under the
# names the recorded release lists in tests/data/github/example/ give
# their assets, and DIR/assets/<asset id> for each, which is where
# tests/gh finds an asset (GH_ASSETS). No network, no runtime, nothing is
# built.
#
#   org.example.Fixture, .Devel   an app and its nightly app, x86_64 and aarch64
#   org.example.Base              a base app without metainfo, aarch64
#
# Usage: make-bundles.sh DIR
set -euo pipefail
(( $# == 1 )) || { echo "usage: make-bundles.sh DIR" >&2; exit 2; }
out=$1
data=$(cd "$(dirname "$0")" && pwd)/data/github/example
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out/assets"

# bundle <app id> <name, empty for no metainfo> <arch>
bundle() {
  local id=$1 name=$2 arch=$3 app=$work/$1-$3
  mkdir -p "$app/files/share/metainfo" "$app/export"
  cat > "$app/metadata" <<EOF
[Application]
name=$id
runtime=org.gnome.Platform/$arch/48
sdk=org.gnome.Sdk/$arch/48
command=fixture
EOF
  if [[ -n $name ]]; then
    cat > "$app/files/share/metainfo/$id.metainfo.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<component type="desktop-application">
  <id>$id</id>
  <name>$name</name>
  <summary>Made for the tests &amp; nothing else</summary>
  <metadata_license>CC0-1.0</metadata_license>
  <project_license>GPL-3.0-or-later</project_license>
</component>
EOF
  fi
  flatpak build-export --arch="$arch" "$work/repo" "$app" >/dev/null
  flatpak build-bundle --arch="$arch" "$work/repo" "$out/$id-$arch.flatpak" "$id"
}

for arch in x86_64 aarch64; do
  bundle org.example.Fixture "Fixture" "$arch"
  bundle org.example.Fixture.Devel "Fixture (Nightly)" "$arch"
done
bundle org.example.Base "" aarch64

# The asset ids of the recorded lists whose names are these bundles.
jq -r 'objects | .assets[]? | "\(.id) \(.name)"' "$data"/*/*.json | sort -u |
  while read -r id name; do
    if [[ -f $out/$name ]]; then ln -sf "../$name" "$out/assets/$id"; fi
  done
