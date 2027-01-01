# shellcheck shell=bash
# Asks the published site about a ref, for scripts/check-new-apps.sh and
# scripts/keep-published.sh, which source this file.

# published <site> <ref> <log>: 0 if the site's repository has this ref
# (an archive repository serves one file per ref), 1 if it answers 404, 2
# for any other answer (a redirect is not followed) or none; why is then
# in the file <log>.
published() {
  local code
  code=$(curl -sS -m 15 -o /dev/null -w '%{http_code}' \
    "$1/repo/refs/heads/$2" 2>"$3") || return 2
  case $code in
    200) return 0 ;;
    404) return 1 ;;
    *) echo "HTTP $code for repo/refs/heads/$2" > "$3"; return 2 ;;
  esac
}
