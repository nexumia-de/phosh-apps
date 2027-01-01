---
type: Reference
title: Dev environment hosts
description: Hosts the cloud dev environment must allow to check the published repository.
tags: [dev-environment, network]
generated: { by: claude-code/2.1.310, at: 2026-10-25T13:00:00Z }
---

# Hosts

Found blocked by the cloud environment's proxy on 2026-10-25 (`curl` →
`CONNECT tunnel failed, response 403`):

- `flatpak.nexumia.de`: the published repository (index, `.flatpakrepo`,
  ostree `repo/`), to check a deploy end to end.
- `suitably.github.io`: the Pages default address, to check that it
  redirects to the custom domain.

After `flatpak.nexumia.de` was allowed (2026-10-25, ~09:50 UTC) the
proxy answered `502` (allowed, but the host could not be reached), and
the last deploy reported its environment URL as `http://flatpak.nexumia.de/`
(Pages had the custom domain but no HTTPS yet). Check the DNS record and
the Pages settings first; see the README setup steps.

On 2026-10-25 ~11:30 UTC, after the `flatpak` CNAME was added in
Cloudflare (the zone that actually serves nexumia.de; the record in
Infomaniak's zone editor had no effect), `flatpak.nexumia.de` reached
GitHub Pages but still presented the `*.github.io` certificate until
GitHub issued the custom-domain certificate.

Checking a change (`scripts/check.sh`) needs apt packages and
`git fetch origin main`; it works on recorded release lists and on
bundles it makes itself. A change that adds a line to `apps.txt` also
downloads that app's release through `gh api`, which the session must
be able to reach, and asks one host:

- `flatpak.nexumia.de` (2027-01-01): `scripts/check-new-apps.sh` asks
  the published repository there whether it has the apps of the new
  lines already (`repo/refs/heads/…`). The cloud proxy refused the host (`403`) until it was
  allowed later that day; the unchanged script then gave all three
  outcomes against the real site (an app it has refused, a move taken
  as one, an app it lacks passed). Where the host is blocked, the check
  passes with the note that nothing was compared, so a clash with a
  published app is only seen by the pull request's run in GitHub
  Actions.

`scripts/check.sh --live`, the whole site from the apps'
releases with a throwaway key, also needs GitHub release downloads
through `gh api`; it takes about four minutes and leaves about 900 MB
in `_site/` (ignored by Git). `scripts/check.sh <bundle-dir>` builds
from local bundles only. `gh release` does not work in a Claude Code
cloud session (GraphQL is refused, 2026-12-23), so the scripts use the
REST API; the session's `gh` reaches only the repositories attached to
it (2027-01-01: Cirro's releases, not those of the other apps), so
`--live` needs a host with access to all of them.
