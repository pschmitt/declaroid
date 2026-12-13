# Stores

## Stores

Each app entry has a `store`, defaulting to whatever the top-level `store:`
key says (which itself defaults to `gplay` if omitted entirely).

### `gplay` (default)

Uses `gplaydl download <pkg> -o <cache-dir>` to fetch the base APK plus any
split APKs, then installs them. gplaydl has a quirk where apps
without a real Play Asset Delivery pack still get a `-asset.apk` file that's
byte-identical to the base APK -- declaroid detects and skips exact
duplicate splits by checksum before installing, so this doesn't cause
`INSTALL_FAILED_INVALID_APK: Split null was defined multiple times`.

On a device with the Play Store, gplay apps are installed with the Play
Store (`com.android.vending`) recorded as their installer, so Play keeps
them updated and a later `generate-config` run recognizes them as `gplay`
(see [Generating a config](commands.md#generating-a-config-from-an-existing-device)).
A single APK goes through `adb install -i com.android.vending`; base plus
splits go through an installer session on the device (`pm install-create
-i com.android.vending`, `install-write`, `install-commit`, from a private
directory under `/data/local/tmp`), because `adb install-multiple -i`
hangs. On a device without the Play Store (no GApps) no installer is
recorded and splits go through `adb install-multiple`.

`declaroid lock` can pin a gplay app to a version code and the NAR hash of its
download (arm64, base + splits + extras). Nix does not download it:
`lib.mkBundle` asks for it with `requireFile`, like a proprietary font, and
`declaroid fetch` adds it to the store outside Nix (or a binary cache
provides it), see [Nix bundles](nix-bundles.md). `apply` then installs the
bundled directory through the same split-install path instead of
downloading.

#### Backends: `gplaydl` and `gplay-cli`

Play apps are downloaded with [gplaydl](https://github.com/rehmatworks/gplaydl)
or [gplay-cli](https://github.com/vichhka-git/gplay-cli) (Rust, packaged in
the flake as `packages.<system>.gplay-cli`, on `declaroid`'s PATH). The
backend is, in this order: the environment variable
`DECLAROID_GPLAY_BACKEND=gplaydl|gplay-cli`, the top-level config key
`gplay_backend:` (it cascades in from `imports:` like `store:` does),
**gplay-cli when a Google account is configured** (below), else gplaydl. It
applies to `apply`, `lock`, `fetch` and `download` (`search` and `add` always
use gplaydl). `fetch` uses the backend recorded in the lock entry, because
the hash depends on it.

Both default to Aurora's shared anonymous token dispenser, whose accounts
Google Play throttles: a `lock` over many apps fails intermittently.
gplay-cli can sign in with a dedicated Google account instead, in either of
two ways (both may be set):

- **A master token** (recommended): a file holding the account's Google
  `aas_et/...` token and the account's address:

  ```console
  $ export DECLAROID_GPLAY_AAS_TOKEN_FILE=/run/secrets/gplay-aas-token
  $ export DECLAROID_GPLAY_EMAIL=me@example.org
  $ declaroid lock -c android/mp4.yaml
  ```

  declaroid creates the session itself: in a private temporary `HOME` (mode
  0700, removed at exit) it runs `gplay-cli auth login -e "$DECLAROID_GPLAY_EMAIL"`
  and feeds the token to the prompt through a pty (a small `python3`
  helper). The token is read from the file by the helper, never an argument
  or environment variable, and blanked in any output. One login serves the
  whole run.
- **A session file**: `gplay-cli auth login --email you@example.org --token ...`
  once (which writes `~/.config/gplay-cli/session.json`) and
  `export DECLAROID_GPLAY_CLI_SESSION=/path/to/session.json`. declaroid
  copies it into the private `HOME`, so your own gplay-cli session is
  untouched. gplay-cli ignores a session older than 12 hours and then
  silently uses an anonymous one; declaroid resets the copy's timestamp to
  avoid that.

With both set, the session file is tried first, and a missing, unusable or
rejected session is replaced by a login with the token (once per call). With
neither, gplay-cli runs anonymously with its own cached session. Declared in
Home Manager with `programs.declaroid.gplay` (see [Install](install.md)).

The files gplay-cli writes differ from gplaydl's: it puts a split app in a
`<pkg>_<version>/` folder (plus an `.apks` bundle, which declaroid turns off
with `--no-bundle`) and a single APK next to it. declaroid moves the `.apk`
files into the app's directory (`<pkg>_<versioncode>_base.apk` and its
splits, or `<pkg>.apk`), so install works as with gplaydl. The different
names mean a different NAR hash: the lock entry records
`"backend": "gplay-cli"` (no field means gplaydl). gplay-cli has no
architecture option (it presents a fixed device profile) and finds the
current version code from `gplay-cli info`.

### `fdroid`

Uses `fdroidcl install <pkg>` against the target device (via
`$ANDROID_SERIAL`, which is how fdroidcl itself picks a device). With an
[`abi:`](config.md#abi----the-cpu-architecture-of-the-device) in the config,
or whenever the F-Droid client is on the device, declaroid instead installs
the APK it picks from the index itself (for the device's ABIs), with the
client as the installer of record so it keeps the app updated; see
[F-Droid auto-updates](fdroid.md). declaroid runs `fdroidcl update`
once per `apply` invocation if any configured app uses this store.
fdroidcl manages its own APK cache; declaroid doesn't wrap it in its own
cache directory.

### `fdroid` with `fdroid_repo`: any other F-Droid-format repo

An app with `store: fdroid` and a `fdroid_repo` comes from that repo instead
of F-Droid's own, e.g. FUTO Keyboard from FUTO's repo:

```yaml
- name: FUTO Keyboard
  pkg: org.futo.inputmethod.latin
  store: fdroid
  fdroid_repo:
    url: https://app.futo.org/fdroid/repo
    fingerprint: 39D47869D29CBFCE4691D9F7E6946A7B6D7E6FF4883497E6E675744ECDFA6D6D
```

`url` is required. `fingerprint` is the SHA-256 of the repo's signing
certificate (as the repo publishes it, with or without colons, any case);
it is optional but recommended. A plain URL string (`fdroid_repo:
https://...`) works too. Share one repo between apps with a YAML anchor.

fdroidcl does not check the signature of an index, so with a fingerprint
declaroid does it: after every index fetch (and when a repo is first set up)
it checks the signer's certificate fingerprint, the signature of the
`index-v1.jar`, and the signed digest of `index-v1.json`; an index that
fails is deleted and the app fails. Without a fingerprint the index is
trusted as served over HTTPS (fdroidcl still checks each APK against the
index's SHA-256). This needs `openssl` and `unzip` (in the Nix package).
`fdroid_repo` has no effect on other stores.

Every repo gets its own isolated fdroidcl config under
`${XDG_CACHE_HOME:-$HOME/.cache}/declaroid/fdroidcl-<host>-<hash of the URL>/`,
for the reasons given next, so repos never mix with each other or with your
real fdroidcl config. `apply`, `download`, `diff`, `lock` and `fetch` and Nix
bundles work as for any fdroid app; `lock` pins the repo's URL plus the
APK's file name and the sha256, like for fdroid apps. To find or add apps
from such a repo use `declaroid search|add|download --fdroid-repo URL
[--fdroid-fingerprint SHA256]` (`add` writes the `fdroid_repo` entry).

### `izzyondroid`

[IzzyOnDroid](https://apt.izzysoft.de/fdroid/) is a separate F-Droid-format
repo (Aliucord, microG, and other apps that don't fit F-Droid's own
build-from-source policy). Mechanically identical to `fdroid` -- same
`fdroidcl install`/`fdroidcl search` -- but fdroidcl merges every *enabled*
repo in a given config into one combined index with no way to scope a
single command to just one repo, and `fdroidcl repo add` isn't idempotent
(it errors if the repo's already registered) and permanently mutates
whichever config it targets. Registering IzzyOnDroid in your real,
system-wide fdroidcl config would therefore leak its apps into every future
plain `store: fdroid` search/install too.

To avoid that, every `store: izzyondroid` operation runs through an
isolated fdroidcl config under
`${XDG_CACHE_HOME:-$HOME/.cache}/declaroid/fdroidcl-izzyondroid/`, seeded on
first use with *only* the IzzyOnDroid repo (F-Droid's own default repos are
removed from it). That isolation is also what makes `search`/`add
--store izzyondroid` correctly scoped to just IzzyOnDroid results with no
extra filtering -- there's nothing else registered in that config to mix
in. Your real `~/.config/fdroidcl` is never touched by this.

`izzyondroid` is the built-in instance of the `fdroid_repo` mechanism above
(its index is pinned to IzzyOnDroid's signing fingerprint).

### `github`

Fetches an APK straight from a GitHub repo's releases, no F-Droid/Play Store
listing required. Needs two extra fields on the app entry:

```yaml
- name: Some App
  pkg: com.example.app
  store: github
  repo: owner/reponame
  asset: 'some-regex\.apk$'   # optional, default: '\.apk$'
```

declaroid queries `GET /repos/<repo>/releases/latest` first; if that repo has
no non-prerelease release (404), it falls back to the most recent entry in
`GET /repos/<repo>/releases` (including prereleases) -- mirroring what you'd
get by just looking at the repo's releases page. The `asset` regex is
matched against release asset filenames via `jq`'s `test()`; it must match
**exactly one** asset, so narrow it down for repos that publish multiple
APKs per release (different ABIs, flavors, debug/release builds, etc). Set
`$GITHUB_TOKEN` to raise the unauthenticated rate limit or access private
repos.

`pkg` still has to be the real Android package ID (used for the
already-installed check and as the cache key) -- declaroid doesn't inspect
the downloaded APK to figure this out for you, so get it from `aapt dump
badging` or by installing once and checking `adb shell pm list packages`.

### `url`

Downloads a single APK from any direct URL with a plain `curl`, no store
metadata or authentication of any kind. Needs a `url` on the app entry:

```yaml
- name: Some App
  pkg: com.example.app
  store: url
  url: https://example.com/path/to/some-app.apk
  sha256: 88fb0aee...11a5bcf3   # optional; verified against the downloaded file
```

Like `github`, `pkg` still has to be the real Android package ID -- it's
used for the already-installed check and as the cache key, not derived from
the download. No split-APK support (single file only) and no `-i` installer
attribution, same reasoning as `github`.

If `sha256` is set, the downloaded file's checksum is verified before
install; a mismatch fails the app and drops the bad file from the cache, so
the next run re-downloads it instead of repeating the same failure forever.

### `local`

Installs an APK (or split APKs) already sitting on disk -- no download at
all. Needs a `path` on the app entry:

```yaml
- name: Some App
  pkg: com.example.app
  store: local
  path: /home/me/apks/some-app.apk        # a single file
  # path: /home/me/apks/some-app-*.apk    # or a glob matching several splits
  # path: /home/me/apks/some-app-splits/  # or a directory (every *.apk in it)
  sha256: 88fb0aee...11a5bcf3             # optional, single file only, see below
```

Like `gplay`, split APKs are deduped by checksum before `adb install-multiple`.

`sha256`, if set, is verified against the resolved file before install --
it requires `path` to resolve to exactly one file (a mismatch, or a
multi-file match with `sha256` set, fails the app rather than guessing
which file it was meant for).

`declaroid lock` can pin a single local file (not a glob or a directory):
the entry is `{"store": "local", "hash": "sha256-...", "path": "..."}`, the
file is added to the Nix store as `<pkg>.apk`, and the bundle has a
`requireFile` for it, so an app that is only distributed as a manual download
(APKMirror) still goes through the bundle and a binary cache (see
[Nix bundles](nix-bundles.md)). `declaroid fetch` adds it again from `path`
on a machine that has the file. `sha256` in the config, if set, is checked
when locking. Other stores' APKs (`github`, `url`, `fdroid`, `izzyondroid`)
are added to the store as `<pkg>.apk` by `lock` as well.

## Caching

Downloads for `gplay`, `github`, and `url` apps are cached under
`${XDG_CACHE_HOME:-$HOME/.cache}/declaroid/<package-id>/`, keyed by package
ID. A cache hit skips the download entirely on the next `apply` run,
which matters because gplay/github/url downloads can be tens to hundreds of MB.
Use `-f`/`--force-download` to bypass the cache for one run, or
`declaroid clear-cache` to wipe it (the whole thing, or just specific
packages: `declaroid clear-cache com.example.app`).

fdroid apps aren't cached by declaroid -- fdroidcl already caches its own
downloads. local apps aren't cached either -- there's nothing to download.

`generate-config`'s resolved app names are cached the same way (as
`<package-id>/.label`), regardless of store.
