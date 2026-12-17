# Nix bundles

## `lock` and Nix bundles: fetching APKs once, with Nix

`declaroid lock -c android/mp4.yaml` pins every app of a config that Nix
can fetch to a URL and sha256, in `android/mp4.lock.json` (`-o FILE` to
write elsewhere; a config's top-level `lock_file: PATH` moves it for good,
which a config generated into the Nix store needs, see
[Device configs in Nix](nix-configurations.md)):

- `github`: the asset of the release `apply` would pick, hashed with the
  digest GitHub publishes for it (downloaded and hashed for older assets);
  the release tag is recorded as `version`.
- `url`: the config's `url` and `sha256` (downloaded and hashed if it has
  none).
- `fdroid` (also with a `fdroid_repo`)/`izzyondroid`: the APK picked for the config's `abi:`
  (see [`abi:`](config.md#abi----the-cpu-architecture-of-the-device)), after
  refreshing the repo index once per run.
- `gplay`: the version code Google Play serves now (`gplaydl info`, or
  `gplay-cli info` with the [gplay-cli backend](stores.md#backends-gplaydl-and-gplay-cli)),
  the architecture (`arm64`) and the SRI NAR hash of the directory
  `gplaydl download PKG -a arm64 -v VERSIONCODE` fills (base APK, splits and
  extras, as `apply` installs them). `lock` downloads it once into a
  temporary directory under the cache root to hash it, adds that directory
  to the Nix store as `<pkg>-<versionCode>` (see below), and does not
  download again while the version code and backend are unchanged. The entry is
  `{"store": "gplay", "versionCode": 85124331, "arch": "arm64", "hash": "sha256-..."}`;
  one made by gplay-cli also has `"backend": "gplay-cli"` (the file names,
  so the hash, differ between the backends; no field means gplaydl).
  It needs `gplaydl` (or `gplay-cli`) and `nix` on the PATH.
- `local`: a single APK file (`path`, `~` is expanded) is pinned by the SRI
  hash of its content: `{"store": "local", "hash": "sha256-...", "path": "~/Downloads/app.apk"}`
  (`path` as written in the config, so `fetch` can find the file again).
  For an app that is only distributed as a manual download (APKMirror).
  A glob or a directory of splits is not locked. If the file does not exist
  on the machine running `lock`, the entry of the last lock is kept.

Every APK `lock` pins (github, url, fdroid, izzyondroid, local) is also
**added to the Nix store** as `<pkg>.apk`, exactly the path the bundle's
`fetchurl` of that name and hash has (`nix-store --add-fixed sha256` of a
file with that name). So the file is in the store from the day it was
locked: a URL that serves another file later (a rolling `latest` release
that CI re-uploads) does not break the bundle, and `fetch --push` can put it
in a binary cache. Adding it is best effort for the URL stores (a warning);
for `local` it is required.

`if:` conditions are not evaluated, so one lock covers every device a
config can match; apps with `state.installed: false` are left out. A
lookup that fails keeps the app's previous entry and makes `lock` fail.
Re-run `lock` to move to newer releases. A release asset that is replaced
in place (a rolling `latest` or nightly tag) fails the Nix fetch with a
hash mismatch if the locked file is in neither the store nor a binary cache
(see above); re-run `lock` then.

The flake's `lib.mkBundle` turns a lock file into one directory of APKs,
`<pkg>.apk` each, every one a fixed-output `fetchurl` (so a URL that still
serves the locked file works without any cache), or, for an app from a
`local` file, a flat `requireFile` named `<pkg>.apk` whose message says to
run `declaroid fetch` (on a machine that has the file). A Google Play app is
instead a directory `<pkg>/` of base and split APKs, and **Nix does not
download it**: Google Play needs an account session and throttles anonymous
ones, which cannot be given to a sandboxed build. It is a `requireFile`, the
way proprietary fonts are handled: a recursive fixed-output store path named
`<pkg>-<versionCode>` with the lock entry's hash, that must already be in the
store (or in a binary cache). Building a bundle whose Play app is missing
fails with a message that names the app, its version code and the command
that adds it:

```console
$ declaroid fetch android/mp4.lock.json
```

The path is exactly what `nix-store --add-fixed --recursive sha256` makes of
a directory named `<pkg>-<versionCode>` holding the APKs, which is what `lock`
and `fetch` add, so lock files made before this change keep working
unchanged.

### `fetch`

`declaroid fetch [LOCKFILE...]` provides every app of the lock files
(default: the lock file of the config `-c`/`$DECLAROID_CONFIG`, like
`lock`; a meta config's devices each) in the store. For each one it
computes the store path (`nix-store --print-fixed-path`), and

1. skips it if the path is valid,
2. else tries to substitute it from the configured binary caches
   (`nix-store --realise`),
3. else gets it outside Nix, checks it against the lock and adds it with
   `nix-store --add-fixed`:
   - a **Google Play app**: downloads exactly that version code with the
     backend and architecture the lock entry names (`gplay-cli download PKG
     VERSIONCODE`, or `gplaydl download PKG -a ARCH -v VERSIONCODE`); NAR hash;
   - an app with a **URL** (github, url, fdroid, izzyondroid): downloads the
     URL. If it now serves another file, that is an error ("Upstream
     changed; re-run `declaroid lock`");
   - an app from a **local file**: copies the file at the entry's `path`, if
     it is there and unchanged; otherwise it is an error that says the
     file is missing (run `fetch` on a machine that has it, with `--push`).

Progress is logged as `[i/N] <name> (<pkg>)` (`<pkg>-<versionCode>` for Play,
`<pkg>.apk` for the rest); it exits non-zero and lists every app it could
not provide. `--push` pushes **every** path of the lock, the ones already
there too, with `niks3 push --stdin` (a warning if `niks3` is not on the
PATH); `-k` only reports what it would do. A download needs the account of
[Stores](stores.md#backends-gplaydl-and-gplay-cli) for reliability, but works
anonymously for the current version of an app too.

Limitation: only the version code Play serves *now* can be relied on. Play
often refuses an older version code (or serves other files, which the hash
check rejects); gplay-cli asks for the code verbatim, gplaydl with `-v`. An
old lock entry therefore has to come from a binary cache (`fetch --push` after
`lock`, on any machine) or be fetched while it is current: run `lock` and
`fetch --push` when you bump a bundle.

```nix
declaroid.lib.mkBundle pkgs {
  lockFile = ./android/mp4.lock.json;
  name = "mp4-apks";
}
```

`lockFiles = [ ./android/mp4.lock.json ./android/zf10.lock.json ]` merges
several locks into one bundle (the last one wins for an app in more than
one). The same app in several bundles is the same store path, so it is
downloaded (or substituted from a binary cache) once for all devices and
hosts.

`apply` installs every app found in the bundle from there (a `<pkg>/`
directory with `adb install-multiple`, like a gplay download) and falls back
to its store for the rest (apps added since the last `lock`). A Play app
that `fetch` downloads with another hash than the lock (Play delivers a
different set of splits than when the lock was made) is refused; `lock` again.
The bundle is, in this order: `--bundle`, `$DECLAROID_BUNDLE`, or
`${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/bundle`. Each can be a
directory or a flake installable (`path:/home/me/dotfiles#android-apks`),
which `apply` builds with `nix build`, but only the packages that run
installs or updates (`<installable>.byPackage."<pkg>".drv`, one output per
package; the bundle as a whole holds the APKs of every device, many of them
in no cache) and only when there is something to install: `--only remove`,
`--only enforce`, `modules`, `grants` and a run with nothing pending never
build, or even evaluate, the bundle. Building is bounded by
`$DECLAROID_BUNDLE_TIMEOUT` (seconds, default 600). What cannot be had (not in
the bundle, in no cache, a Play app that `declaroid fetch` has not added yet,
too slow) is installed from its store; a single line says how many
(`bundle: 3 APK(s) not in any cache; using the stores`), nix's own per-path
errors only show with `--verbose` -- a warning, not an error. The Home Manager module's `bundle` option
writes that file:

```nix
programs.declaroid.bundle = "path:${config.home.homeDirectory}/dotfiles#android-apks";
```

A string keeps the APKs out of the Home Manager closure: only hosts that
run `apply` substitute them, when they do. Set it to the bundle package
itself to put them into the closure instead.
