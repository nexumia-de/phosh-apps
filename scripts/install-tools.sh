#!/usr/bin/env bash
# Installs the apt packages scripts/build-site.sh needs, unless all of them
# are there. scripts/check.sh and the publishing run of
# .github/workflows/publish.yml call it, so both build with the same tools.
# Works as root without sudo.
#
# Usage: install-tools.sh [PACKAGE...]     further packages (the tests')
set -euo pipefail

# build-update-repo renders the AppStream icons with gdk-pixbuf (librsvg2).
# curl: keep-published.sh and check-new-apps.sh ask the published site.
packages=(flatpak ostree librsvg2-common curl "$@")

missing=()
for package in "${packages[@]}"; do
  status=$(dpkg-query -W -f='${Status}' "$package" 2>/dev/null || true)
  [[ $status == "install ok installed" ]] || missing+=("$package")
done
(( ${#missing[@]} )) || exit 0

sudo=()
(( EUID == 0 )) || sudo=(sudo)
apt=("${sudo[@]}" env DEBIAN_FRONTEND=noninteractive apt-get
  -o DPkg::Lock::Timeout=120 -o Acquire::Retries=5)
"${apt[@]}" update -q
"${apt[@]}" install -y -q --no-install-recommends "${missing[@]}"
