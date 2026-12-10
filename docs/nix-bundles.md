# Nix bundles

## `lock` and Nix bundles: fetching APKs once, with Nix

`declaroid lock -c android/mp4.yaml` pins every app of a config that Nix
can fetch to a URL and sha256, in `android/mp4.lock.json` (`-o FILE` to
write elsewhere):

- `github`: the asset of the release `apply` would pick, hashed with the
  digest GitHub publishes for it (downloaded and hashed for older assets);
  the release tag is recorded as `version`.
- `url`: the config's `url` and `sha256` (downloaded and hashed if it has
  none).
- `fdroid`/`izzyondroid`: the APK fdroidcl picks, after refreshing the
  repo index once per run.
- `gplay`: the version code Google Play serves now (`gplaydl info`, or
  `gplay-cli info` with the [gplay-cli backend](stores.md#backends-gplaydl-and-gplay-cli)),
  the architecture (`arm64`) and the SRI NAR hash of the directory
  `gplaydl download PKG -a arm64 -v VERSIONCODE` fills (base APK, splits and
  extras, as `apply` installs them). `lock` downloads it once into a
  temporary directory under the cache root to hash it, and not again while
  the version code and backend are unchanged. The entry is
  `{"store": "gplay", "versionCode": 85124331, "arch": "arm64", "hash": "sha256-..."}`;
  one made by gplay-cli also has `"backend": "gplay-cli"` (the file names,
  so the hash, differ between the backends; no field means gplaydl).
  It needs `gplaydl` (or `gplay-cli`) and `nix` on the PATH.
- `local` apps are not locked: they already name a file.

`if:` conditions are not evaluated, so one lock covers every device a
config can match; apps with `state.installed: false` are left out. A
lookup that fails keeps the app's previous entry and makes `lock` fail.
Re-run `lock` to move to newer releases. A release asset that is replaced
in place (a rolling `latest` or nightly tag) fails the Nix fetch with a
hash mismatch until the next `lock`.

The flake's `lib.mkBundle` turns a lock file into one directory of APKs,
`<pkg>.apk` each, every one a fixed-output `fetchurl`. A Google Play app is
instead a directory `<pkg>/` of base and split APKs: a fixed-output
derivation (`outputHashMode = "recursive"`) whose builder runs `gplaydl`
(the flake's own, passed in by `lib.mkBundle`) with the pinned version code,
or `gplay-cli` for an entry whose `backend` is `gplay-cli`, anonymously
(the Google account session of `lock` is not available in the sandbox).
Once built and pushed to a binary cache, hosts substitute it even after Play
stops serving that version; building it anew needs Play to still serve it
and an anonymous token from the dispenser:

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
to its store for the rest (apps added since the last `lock`). A rebuilt
gplay fixed-output derivation fails with a hash mismatch if the Play
dispenser's device profile delivers a different set of splits; `lock` again.
The bundle is, in this order: `--bundle`, `$DECLAROID_BUNDLE`, or
`${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/bundle`. Each can be a
directory or a flake installable (`path:/home/me/dotfiles#android-apks`),
which `apply` builds with `nix build` first; a bundle that cannot be built
is a warning, not an error. The Home Manager module's `bundle` option
writes that file:

```nix
programs.declaroid.bundle = "path:${config.home.homeDirectory}/dotfiles#android-apks";
```

A string keeps the APKs out of the Home Manager closure: only hosts that
run `apply` substitute them, when they do. Set it to the bundle package
itself to put them into the closure instead.
