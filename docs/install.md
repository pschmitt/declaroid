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
  };
}
```

Setting `configPath` is optional but recommended over relying on
`$DECLAROID_CONFIG` alone: a shell whose environment predates that
variable being set (a long-lived tmux pane, a stale SSH session) never
re-sources it and silently falls back to whatever's already at the default
path -- which `apply --enforce` can then read as "nothing is configured"
and offer to uninstall everything. Managing the path itself makes it
correct everywhere, with no session-variable sourcing involved.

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
