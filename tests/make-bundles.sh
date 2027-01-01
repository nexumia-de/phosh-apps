#!/usr/bin/env bash
# Makes small Flatpak bundles of an invented app, laid out as
# scripts/fetch-bundles.sh leaves the downloads of one app: the stable
# app and its nightly app for x86_64 and aarch64. For tests/test-site.sh;
# no network, no runtime, nothing is built.
#
# Usage: make-bundles.sh DIR
set -euo pipefail
(( $# == 1 )) || { echo "usage: make-bundles.sh DIR" >&2; exit 2; }
out=$1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# bundle <app id> <name> <arch> <file>
bundle() {
  local id=$1 name=$2 arch=$3 file=$4 app=$work/$1-$3
  mkdir -p "$app/files/share/metainfo" "$app/export" "$(dirname "$file")"
  cat > "$app/metadata" <<EOF
[Application]
name=$id
runtime=org.gnome.Platform/$arch/48
sdk=org.gnome.Sdk/$arch/48
command=fixture
EOF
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
  flatpak build-export --arch="$arch" "$work/repo" "$app" >/dev/null
  flatpak build-bundle --arch="$arch" "$work/repo" "$file" "$id"
}

for arch in x86_64 aarch64; do
  bundle org.example.Fixture "Fixture" "$arch" \
    "$out/example_fixture/stable/org.example.Fixture-$arch.flatpak"
  bundle org.example.Fixture.Devel "Fixture (Nightly)" "$arch" \
    "$out/example_fixture/nightly/org.example.Fixture.Devel-$arch.flatpak"
done
