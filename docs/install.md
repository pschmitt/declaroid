# Install

## Nix flake

```console
$ nix run github:pschmitt/declaroid -- apply
```

Or add it as a flake input and use `packages.<system>.declaroid` /
`packages.<system>.default`:

```nix
{
  inputs.declaroid.url = "github:pschmitt/declaroid";

  outputs = { self, nixpkgs, declaroid, ... }: {
    # e.g. in a Home Manager module
    home.packages = [
      declaroid.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
}
```

The flake also exposes `packages.<system>.gplaydl` on its own, in case you
just want that.

## Home Manager module

The flake also exposes `homeManagerModules.default`, which installs the
package and (optionally) manages
`${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/apps.yaml` for you:

```nix
{
  imports = [ declaroid.homeManagerModules.default ];

  programs.declaroid = {
    enable = true;
    # Out-of-store symlink, not a Nix-store copy -- see configPath's own
    # description for why (meta-configs' configs: entries need real
    # sibling files on disk).
    configPath = "${config.home.homeDirectory}/dotfiles/android/all.yaml";
    # Optional: install from a Nix-built APK bundle (see `lock`).
    bundle = "path:${config.home.homeDirectory}/dotfiles#android-apks";
    # Optional: a Google account for the Play downloads (credentials are
    # runtime paths, e.g. sops-nix secrets, never store paths). With one,
    # gplay-cli is the default backend.
    gplay = {
      email = "me@example.org";
      aasTokenFile = "/run/secrets/declaroid-gplay-aas-token";
      # sessionFile = "/run/secrets/declaroid-gplay-session.json";
    };
  };
}
```

`gplay.email`, `gplay.aasTokenFile` and `gplay.sessionFile` become the
session variables `DECLAROID_GPLAY_EMAIL`, `DECLAROID_GPLAY_AAS_TOKEN_FILE`
and `DECLAROID_GPLAY_CLI_SESSION` (see
[Stores](stores.md#backends-gplaydl-and-gplay-cli)); `aasTokenFile` needs
`email`, and neither file may be a Nix store path.

Setting `configPath` is optional but recommended over relying on
`$DECLAROID_CONFIG` alone: a shell whose environment predates that
variable being set (a long-lived tmux pane, a stale SSH session) never
re-sources it and silently falls back to whatever's already at the default
path -- which `apply --enforce` can then read as "nothing is configured"
and offer to uninstall everything. Managing the path itself makes it
correct everywhere, with no session-variable sourcing involved.

### Declaring devices in Nix

Instead of `configPath`, `devices` declares the configs in Nix, one
attribute per device. Each takes every top-level config key (`device`,
`store`, `enforce`, `root`, `xposed`, `obtainium`, ...) and `apps`, whose
entries take every app key:

```nix
programs.declaroid = {
  enable = true;
  devices.phone = {
    device = "redfin";
    store = "gplay";
    apps = [
      { name = "Google Maps"; pkg = "com.google.android.apps.maps"; }
      { name = "Aurora Store"; pkg = "com.aurora.store"; store = "fdroid"; }
      {
        name = "My app";
        pkg = "org.example.app";
        store = "github";
        repo = "example/app";
        # optional: an APK from Nix, installed from the bundle
        apk = pkgs.fetchurl { url = "https://example.org/app.apk"; hash = "sha256-..."; };
      }
    ];
    # optional: the APKs of a `declaroid lock` file
    # lockFile = ./phone.lock.json;
  };
};
```

The module writes a meta config over the devices to
`~/.config/declaroid/apps.yaml`, so `declaroid apply` applies every
device, and each device's own config to
`~/.config/declaroid/devices/NAME.yaml` (for `-c`, or `lock -c ... -o`). Every `apk` and `lockFile` goes into the default `bundle` (see
[Nix bundles](nix-bundles.md)); an app without one installs from its
`store:`. Composition is plain Nix (`let` bindings, `++`, `lib.optionals`);
`imports:` with absolute paths still works for app lists kept as YAML.
`extraConfigs` adds device configs kept as YAML (absolute paths) to the
same meta config, so devices can move to Nix one at a time.

## Manually

`declaroid` is a single bash script with no build step. Its runtime
dependencies are:

- [`adb`](https://developer.android.com/tools/adb) (`android-tools`)
- [`yq`](https://github.com/mikefarah/yq) (the Go/mikefarah one, not the
  Python/kislyuk one)
- `curl`, `jq`, coreutils (`sha256sum`, `mkdir`, ...), `find`
- [`gplaydl`](https://github.com/rehmatworks/gplaydl) -- only needed for
  `store: gplay` apps
- [`fdroidcl`](https://github.com/Hoverth/fdroidcl) -- only needed for
  `store: fdroid`/`store: izzyondroid` apps (declaroid checks for it lazily,
  only if your config actually uses one of those stores)
- [`fzf`](https://github.com/junegunn/fzf) -- only needed by `add` when a
  search matches more than one app
- `aapt2` (nixpkgs: `aapt`) -- optional, only used by `generate-config` to
  read human-readable app names; falls back to the package ID if missing
- [`tsvtool`](https://github.com/pschmitt/tsvtool) -- optional, prettier
  table output for `devices`/`diff`; falls back to `column -t`

Put `declaroid` on your `$PATH` and make sure the above are too.

## Shell completion

A zsh completion function is at
[`completions/_declaroid`](../completions/_declaroid) -- it completes
commands, flags, and `-d`/`--device` from currently connected adb devices
(serial + model/codename). The Nix package installs it to
`share/zsh/site-functions/_declaroid` automatically; if `declaroid` is on
your `$fpath` via that or your own `.zshrc`, completion just works.
