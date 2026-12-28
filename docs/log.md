# Directory Update Log

## 2026-12-28
* **Update**: `apps.txt` lists `nexumia-de/semita`: Venue Map (`de.nexumia.Semita`) from its newest tag release (`v0.1.0` brings the stable app for x86_64 and aarch64), Venue Map (Nightly) from the pre-release `nightly`.

## 2026-12-22
* **Update**: `.github/rulesets/main.json` requires the `build` job of *Publish* (strict, bound to GitHub Actions), so a pull request that breaks the site build, for example with a bad line in `apps.txt`, can no longer be merged (#29). `build` has no path filter and reports on every pull request. A missing app release turns it red for unrelated pull requests too; the scheduled run on `main` fails then as well. The live ruleset already required `build` on 2026-12-22, but not strict.
* **Update**: `publish.yml` also runs on pull requests, so a change (such as a Dependabot bump of an action) gets a check before it is merged. Such a run only builds the site and uploads the Pages artifact: it signs with a throwaway GPG key, never receives the secret `FLATPAK_GPG_KEY`, skips `deploy` and has its own concurrency group, so it never queues behind or cancels a deployment. Tested locally: the pull-request key path, the missing-secret error, a full `build-site.sh` run with the throwaway key, the archive step of `actions/upload-pages-artifact` v5.0.1 and `flatpak remote-ls`/`remote-info` on the result and on the live repository.

## 2026-12-11
* **Update**: `apps.txt` lists `suitably/LocalGameGalaxy ludus-v*`: Party Games (`de.nexumia.Ludus`, the Nexumia host app in that repository's `linux/` folder) from its releases `ludus-v<version>`, Party Games (Nightly) from the pre-release `ludus-nightly`. The repository's own `v*` releases are the Nexumia web app and are not read.

## 2026-12-07
* **Update**: `apps.txt` lists `nexumia-de/mirage` and `nexumia-de/taberna` without a tag: their stable releases (Mirage `v1.1.0`, Taberna `v0.1.0`) bring the stable app for x86_64 and aarch64, so Location Simulator (`de.nexumia.Mirage`) and Good Places (`de.nexumia.Taberna`) are published from the newest tag release, and the nightly apps from the pre-release `nightly` as before.

## 2026-12-04
* **Update**: `apps.txt` lists `nexumia-de/taberna nightly`: Good Places (Nightly) (`de.nexumia.Taberna.Devel`) is published from its pre-release `nightly`. Taberna has no stable tag release yet, and a line without a tag would fail the run; the tag goes away once Taberna releases `v<version>`.

## 2026-12-04
* **Update**: `apps.txt` lists `nexumia-de/mirage nightly`: Location Simulator (Nightly) (`de.nexumia.Mirage.Devel`) is published from its pre-release `nightly`. Mirage has no stable tag release yet, and a line without a tag would fail the run; like Nuntius' `rolling` before its first tag, the tag goes away once Mirage releases `v<version>`.

## 2026-11-28
* **Update**: `apps.txt` reads Emptio, Mixtura and Culina from `nexumia-de/domus`, where the domus repository moved (domus `docs/move-to-nexumia-de.md`). Its five releases (`emptio-v0.1.0`, `emptio-v0.2.0`, `emptio-v0.2.1`, `mixtura-v0.1.0`, `culina-v0.1.0`) were copied there with their files in the original order, so the newest matching release is the same as before until the next release of each app.

## 2026-11-22
* **Update**: `apps.txt` lists `nexumia-de/nuntius` without a tag: its first stable release `v0.2.0` carries the stable app for x86_64 and aarch64, so the stable app now comes from the newest tag release instead of the rolling release `rolling`.

## 2026-11-21
* **Update**: `apps.txt` lists `suitably/domus mixtura-v*` (Drink Builder) and `suitably/domus culina-v*` (Cook's Notebook), after their first releases `mixtura-v0.1.0` and `culina-v0.1.0`. The Emptio line works in real publish runs since suitably/domus became public (a private repository's releases cannot be read with this repository's token).
* **Update**: `apps.txt` takes a line `owner/repo <prefix>v*` for one app of a repository with several apps (the domus repository holds Emptio, Mixtura and Culina): the stable app comes from the newest release whose tag matches, the nightly app from the pre-release `<prefix>nightly`. `suitably/domus emptio-v*` publishes Emptio (Shopping List). Tested locally with a stand-in `gh`: the newest matching tag is taken, two apps of one repository download into separate folders, a pattern without a release and a pattern not ending in `v*` fail the run. No real publish run tested it.

## 2026-11-19
* **Update**: `build-site.sh` fails the publish run, naming the app, if a stable release does not bring the stable app (not only `.Devel` or the source bundles) for every architecture in `STABLE_ARCHES` (x86_64 and aarch64), or a release `<tag>` from `apps.txt` brings no app. Before, such a release was published silently and the phone saw only the nightly app. Tested locally with generated bundles and a stand-in `gh`.

## 2026-11-17
* **Update**: `apps.txt` lists `nexumia-de/vestigia`, the location history app for Dawarich (visible name Travel Log); its first release `v0.1.0` and the nightly app `de.nexumia.Vestigia.Devel` are published with the others.

## 2026-11-16
* **Fix**: The comment at the top of `apps.txt` still described the rolling release `latest`; it now names the stable tag release and the `nightly` pre-release that `build-site.sh` reads.

## 2026-11-08
* **Update**: `AGENTS.md` imports only `agents/core.md` from phosh-toolkit instead of its whole `AGENTS.md`, so the GTK app rules and the list of rules that do not apply are gone (toolkit decision "lean agent rules", to use fewer tokens per session).

## 2026-11-05
* **Update**: `apps.txt` lists `nexumia-de/pensum`, tasks and time tracking in Super Productivity's backup format; its first release `v0.1.0` is published with the others; the nightly app `de.nexumia.Pensum.Devel` follows once its pre-release `nightly` exists (none yet on 2026-11-05).

## 2026-11-04
* **Update**: `apps.txt` lists `nexumia-de/pulsus`, the viewer for the health data Amazfish downloads from the watch; its first release `v0.1.0` and the nightly app `de.nexumia.Pulsus.Devel` are published with the others.
* **Nuntius**: `nexumia-de/nuntius rolling` publishes Nuntius (`de.nexumia.Nuntius`, a Matrix chat app forked from Fractal) from its rolling release `rolling`, which every push to its `phosh` branch replaces. It does not use phosh-toolkit's Flatpak workflow yet (nexumia-de/nuntius#3), so there is no stable tag release.
* **Update**: `apps.txt` lists `nexumia-de/nauta`, the Navidrome client; its first release `v0.1.0` and the nightly app `de.nexumia.Nauta.Devel` are published with the others.

## 2026-10-29
* **ATL engine**: `apps.txt` takes an optional release tag per line; `nexumia-de/android_translation_layer engine` publishes the ATL engine Flatpak (`de.nexumia.atl.BaseApp`), a base app for Android app Flatpaks generated on the phone. Apps without metainfo stay off the page. Tested locally with the engine and Cirro's aarch64 bundles.

## 2026-10-25
* **Update**: `apps.txt` lists `nexumia-de/cirro` (the current owner; `suitably/cirro` only worked through GitHub's redirect); README links and commands name `nexumia-de`. The actions in `publish.yml` are pinned to commit SHAs with the version as comment (toolkit [dependency updates](../../phosh-toolkit/docs/dependency-updates.md)).
* **Update**: The site's index page links the support page on Liberapay, and `.github/FUNDING.yml` lists it (toolkit [support for development](../../phosh-toolkit/docs/support.md)).
* **Update**: `build-site.sh` publishes two channels per app (toolkit decision [release channels from main and tags](../../phosh-toolkit/docs/decisions/release-channels.md)): the stable app from the newest non-pre-release release (a tag `v<version>`; none fails the run) and, if present, the nightly app `<app id>.Devel` from the pre-release `nightly`. The rolling release `latest` is no longer read. README and `AGENTS.md` updated.
* **Update**: README and [dev environment](dev-environment.md): nexumia.de DNS is served by Cloudflare, Infomaniak is only the registrar; the `flatpak` CNAME belongs in Cloudflare (DNS only). With it, the host reaches GitHub Pages; HTTPS waits for GitHub's certificate.
* **Update**: Dependabot keeps the GitHub Actions in `publish.yml` current. The apps' CI now also releases source bundles (`<bundle>-sources-<arch>.flatpak`), which `build-site.sh` imports like the app bundles, so the repository serves `runtime/<app id>.Sources` (see the toolkit's [licensing](../../phosh-toolkit/docs/licensing.md)). [Dev environment](dev-environment.md): `flatpak.nexumia.de` answered `502` after being allowed; the deploy URL was still `http://`.
* **Update**: `apps.txt` lists `suitably/cirro`, where the Wetterblick code moved.
* **Creation**: [Dev environment hosts](dev-environment.md): `flatpak.nexumia.de` and `suitably.github.io` are blocked in the cloud environment.
* **Update**: Repository served at the custom domain `https://flatpak.nexumia.de/`, remote and file renamed to `nexumia` / `nexumia.flatpakrepo` (see the toolkit decision [domain-based names](../../phosh-toolkit/docs/decisions/domain-names.md)). README lists the DNS and Pages custom-domain setup; the `flatpak` record must be plain DNS (not a reverse-proxy route such as Pangolin) and overrides a wildcard.

## 2026-10-24
* **Initialization**: Created the repository: `apps.txt`, `scripts/build-site.sh` (imports the bundles, signs, writes `.flatpakrepo`, one `.flatpakref` per app and an index page) and the Pages publish workflow. Verified locally with a Wetterblick x86_64 bundle: signed install over HTTP, AppStream data with icons, `.flatpakref` install, no update for an unchanged re-import.
