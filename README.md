# phosh-apps

One Flatpak repository with all suitably Phosh apps, served from GitHub
Pages under the custom domain <https://flatpak.nexumia.de/>. Each app keeps its own
repository; this one only collects their builds.

## Install on the phone

Open <https://flatpak.nexumia.de/> on the phone and tap an
app: GNOME Software installs it and adds the repository. Or once, in a
terminal:

```sh
flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
flatpak remote-add --user --if-not-exists nexumia https://flatpak.nexumia.de/nexumia.flatpakrepo
```

After that every app shows up in GNOME Software and updates arrive there.

## How it works

1. An app repository builds with the
   [phosh-toolkit Flatpak workflow](https://github.com/nexumia-de/phosh-toolkit/blob/main/docs/flatpak-workflow.md)
   and `release: true` (plus `nightly: true`): a tag `v<version>`
   attaches the x86_64 and aarch64 bundles to its GitHub Release (the
   stable app), every push to `main` replaces those of the pre-release
   `nightly` (the app `<app id>.Devel`, e.g. "Cirro (Nightly)"). See
   [release channels](https://github.com/nexumia-de/phosh-toolkit/blob/main/docs/flatpak-workflow.md#release-channels).
2. `.github/workflows/publish.yml` downloads, for every repository in
   [apps.txt](apps.txt) (`owner/repo <app id>`), the bundles of its newest
   non-pre-release release and, if present, of `nightly` (or, for a line
   `owner/repo <app id> <tag>`, of release `<tag>`: the ATL engine; for a line
   `owner/repo <app id> <prefix>v*`, of the newest release whose tag matches and of
   the pre-release `<prefix>nightly`: one app of a repository with several,
   e.g. `nexumia-de/domus de.nexumia.Emptio emptio-v*`), compares each
   with the digest GitHub has for it, imports them into a signed
   repository (`scripts/build-site.sh`, which calls
   `fetch-bundles.sh`, `build-repo.sh` and `write-site.sh`) and deploys
   it to Pages. An app
   without a usable release does not stop the others: if a stable release
   does not bring the stable app (not only the sources) for both x86_64
   and aarch64, or a release `<tag>` brings no app at all, the missing
   part stays as the site has it, and the run ends red after the
   deployment, naming the app. For a nightly release it is only a
   warning ([decision](docs/decisions/keep-published-apps.md)). The run
   fails and publishes nothing if a
   bundle carries anything but the app of its line: `<app id>` and
   `<app id>.Sources`, from a nightly release `<app id>.Devel` and
   `<app id>.Devel.Sources`. So whoever can attach a file to a release of
   one listed repository cannot ship an update of another one's app. It runs
   when an app notifies it, daily at 04:17 UTC, on pushes here and by
   hand.

Details: [phosh-toolkit/docs/app-repository.md](https://github.com/nexumia-de/phosh-toolkit/blob/main/docs/app-repository.md).

## One-time setup

1. **Pages**: Settings → Pages → Source: *GitHub Actions*; Custom
   domain: `flatpak.nexumia.de`, then *Enforce HTTPS*. DNS for
   nexumia.de is served by **Cloudflare** (Infomaniak is only the
   registrar and shows "external DNS zone"; records in its zone editor
   are ignored). In Cloudflare: `flatpak  CNAME  <owner>.github.io.`
   (the owner of this repository), proxy status **DNS only**. This is a plain DNS record, not a reverse-proxy
   route (e.g. Pangolin): GitHub must see its own IP to issue the HTTPS
   certificate. A specific `flatpak` record wins over a wildcard
   `*.nexumia.de` that points to a proxy. Also verify `nexumia.de` in the account or
   organization settings (Pages → Add a domain, a DNS TXT record) so no
   other GitHub account can claim the subdomain.
   The workflow takes the site URL from Pages, so the published remote
   files use the custom domain once it is set.
2. **Signing key** (on your own machine, needs `gpg` and `gh`):

   ```sh
   export GNUPGHOME=$(mktemp -d)
   gpg --batch --passphrase '' --quick-gen-key 'nexumia Phosh apps' ed25519 sign never
   gpg --armor --export-secret-keys | gh secret set FLATPAK_GPG_KEY --repo nexumia-de/phosh-apps
   gpg --armor --export-secret-keys > phosh-apps-signing-key.asc   # back it up safely
   ```

   Keep the backup: with a new key, every phone has to remove and re-add
   the repository.
3. **Optional, instant publishing**: create a fine-grained token with
   *Contents: read and write* on `nexumia-de/phosh-apps` and store it as
   secret `PUBLISH_TOKEN` in each app repository. Without it, new builds
   appear after the daily run (or start *Publish* by hand).
4. **Branch protection**: Settings → Rules → Rulesets → *Import a
   ruleset* with [.github/rulesets/main.json](.github/rulesets/main.json)
   (requires the `build` job of *Publish*; on pull requests it signs the
   site with a throwaway key and never deploys it). See the
   toolkit's [branch protection](https://github.com/nexumia-de/phosh-toolkit/blob/main/docs/branch-protection.md).

## Check a change

```sh
scripts/check.sh
```

Checks `apps.txt`, runs the tests in `tests/` and builds a small site
into `_site/`, signed with a throwaway key; the `build` job runs the
same command on a pull request. It needs a Debian or Ubuntu host and
installs missing packages:

- `tests/test-fetch.sh`: which bundles `scripts/fetch-bundles.sh` takes
  for each kind of line in `apps.txt`, against recorded release lists
  (`tests/data/github/`, Cirro's real one and hand-written ones) through
  `tests/gh`, a stand-in for `gh`.
- `tests/test-site.sh`: `scripts/build-site.sh` as the publishing run
  calls it, with `tests/gh` serving bundles of invented apps
  (`tests/make-bundles.sh`): a client that knows only the published key
  pulls every app, one with another key is refused, a stable release
  without an architecture or a bundle that carries another app than its
  line says fails the build.
- `tests/test-keep-published.sh`: the same with `--keep-published`, as
  the publishing run calls it, and releases that are empty, incomplete or
  missing: the app stays as a published site on 127.0.0.1 has it, the
  others are published; without a clear answer of that site nothing is.
- `tests/test-new-apps.sh` and then `scripts/check-new-apps.sh`: the
  lines of `apps.txt` that `main` on `origin` does not have are
  downloaded from the apps' real releases with `gh` and imported. A
  mistyped repository or app id, an app without its first release, a
  release without aarch64 or a missing tag fails here, before the merge. So
  does a new line whose app the published site (`SITE_URL`) has already
  while no line is removed or changed: the publishing run would import
  the app twice and fail. The site answers 200 for an app it has and
  404 for one it has not; with any other answer, or none, that app is
  not compared and the run prints a note, unless another answer already
  refuses the line. Not seen either: a clash when the
  change also removes or changes another line (taken as a move, with a
  note), a clash with an app whose line is merged but not published
  yet, and, on a branch behind `main`, lines the branch lacks count as
  removed. A site that is older than `apps.txt` can also refuse a line
  wrongly until the next publishing run.

Lines that were in `apps.txt` before are not asked: a broken release of
another app turns the publishing run red, not every pull request here. So a
change that does not touch `apps.txt` needs no network besides apt and
`git fetch origin main`. `scripts/check.sh --live` downloads the bundles of every
app with `gh` and builds the whole site as the publishing run does, but
fails on an app without a usable release
(about four minutes, 900 MB in `_site/`); run it before changing how
bundles are downloaded or imported. `scripts/check.sh <bundle-dir>`
builds from local bundles.

## Add an app

1. In the app repository's Flatpak workflow, pass `release: true` and
   `publish-repo: nexumia-de/phosh-apps` and give the job
   `permissions: { contents: write }` (see the toolkit docs).
2. Push its first tag `v<version>`, then add `owner/repo <app id>` (the
   stable app's id, without `.Devel`) to [apps.txt](apps.txt); a listed
   app without a stable release turns the publish run red. The pull request's
   check downloads the bundles of the new line and fails if they carry
   another app id or the stable app is missing for x86_64 or aarch64, so
   the line can only be merged once the release is there.
   An app that moves to another repository or release: change or remove
   its old line in the same pull request; with the old line kept the
   check refuses the new one, because the site has the app already.
