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
- `gplay` and `local` apps are not locked: Play needs an authenticated
  download, so those stay on declaroid's own cache.

`if:` conditions are not evaluated, so one lock covers every device a
config can match; apps with `state.installed: false` are left out. A
lookup that fails keeps the app's previous entry and makes `lock` fail.
Re-run `lock` to move to newer releases. A release asset that is replaced
in place (a rolling `latest` or nightly tag) fails the Nix fetch with a
hash mismatch until the next `lock`.

The flake's `lib.mkBundle` turns a lock file into one directory of APKs,
`<pkg>.apk` each, every one a fixed-output `fetchurl`:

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

`apply` installs every app found in the bundle from there and falls back
to its store for the rest (gplay apps, apps added since the last `lock`).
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
