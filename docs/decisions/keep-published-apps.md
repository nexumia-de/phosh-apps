---
type: Decision Record
title: An app without a usable release stays as published
description: One app's missing, empty or incomplete release no longer stops the publishing run; its last published build is taken over from the site, and for a stable app the run ends red after the deployment.
tags: [decision, publishing, releases, nightly]
generated: { by: claude-code/2.1.358, at: 2027-01-01T11:06:05Z }
sources:
  - id: issue
    resource: https://github.com/nexumia-de/phosh-apps/issues/36
    title: One app without a usable release stops publishing for every app
---

# Problem

Every publishing run builds the repository from nothing and failed on the
first app without a usable release, so no app got updates. The apps'
workflow replaces the nightly files one by one (delete, then upload),
which opens such a window on every push: seven runs failed on
2027-01-01 between 02:29 and 03:31 UTC because Mirage's nightly release
was empty.[^issue]

# Decision

The publishing run (`scripts/build-site.sh --keep-published FILE`)
publishes what is usable and takes the rest from the published site
(`scripts/keep-published.sh`):

| What is wrong | Published | Run |
|---|---|---|
| A nightly release is empty, lacks an architecture, cannot be downloaded or does not match its digest; GitHub gives no clear answer whether there is one | the published nightly app, for each architecture that is missing | green, with a warning |
| The same for a stable release, or there is none; a release `<tag>` brings no app | the published app, for each architecture that is missing | red **after** the deployment (job *Every app has a usable release*) |
| The site does not have the app either | the other apps | as above |
| There is no nightly release (GitHub's 404) | no nightly app | green |
| An app is missing and the site gives no clear answer, or its commit is not signed with our key | nothing, the site stays as it is | red |
| A bundle carries another line's app | nothing, the site stays as it is | red |

- A nightly app is only a warning because the next push repairs it, and
  the app's own run is red when its upload failed.
- No clear answer from the site stops everything because deploying
  without the app would remove the only good copy of it.
- Another line's app still stops everything: that is a wrong line or an
  attack, not a release that is late
  ([log](../log.d/2027-01-01-34-app-id-per-line.md)).
- The app's sources are taken over together with the app.

# Why from the site and not from a cache

The issue suggested to cache the last good bundles by asset id. The
published repository already is that store: it has exactly the last good
build of every app, signed, without a cache that can be evicted, go
stale or keep an app whose line is gone. The commits are copied
unchanged, so phones see no update. Skipping the app instead would take it
out of the repository until the next run, and out of GNOME Software.

# Limits

- New lines stay strict: `scripts/check-new-apps.sh` (every pull request)
  and `scripts/check.sh --live` fail on an app without a usable release.
- The tests use a server on 127.0.0.1. Against the real site the script
  was tried by hand on 2027-01-01 (four apps, 4 to 23 seconds each; one
  pull got a single 503, hence the three attempts). The last job of the
  workflow does not run on pull requests.
- The window itself closes in the toolkit's workflow:
  [phosh-toolkit#289](https://github.com/nexumia-de/phosh-toolkit/issues/289).

[^issue]: phosh-apps issue 36
