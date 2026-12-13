# Device configs in Nix

A device config can be a set of Nix modules instead of YAML, evaluated with
the module system like a NixOS host. Shared app lists become modules that
devices import, and Nix checks types and conflicts before anything runs on
a device. declaroid itself still reads YAML: Nix writes it.

## A flake output per device

```nix
# flake.nix
{
  inputs.declaroid.url = "github:pschmitt/declaroid";

  outputs = { self, nixpkgs, declaroid, ... }: {
    declaroidConfigurations.phone = declaroid.lib.declaroidConfiguration {
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      name = "phone";
      modules = [ ./android/phone.nix ];
    };
  };
}
```

```nix
# android/phone.nix
{ ... }:
{
  imports = [ ./profiles/base.nix ./profiles/chat.nix ];

  device = "redfin";
  root.framework = "apatch";
  settings.charging_limit = 70;

  apps = {
    "org.mozilla.firefox".name = "Firefox";
    # Turn off an app that a profile adds.
    "com.whatsapp".enable = false;
  };

  modules.magic_mount_rs = {
    name = "Magic Mount-rs";
    source = "github";
    repo = "Tools-cx-app/meta-magic_mount-rs";
    asset = "arm64\\.zip$";
  };

  # APKs of `declaroid lock` for the bundle. `lock` writes them back to
  # the same file in the checkout (`lockPath`, see below).
  lockFile = ./phone.lock.json;
}
```

```nix
# android/profiles/base.nix
{ lib, ... }:
{
  store = lib.mkDefault "gplay";
  enforce = lib.mkDefault true;
  settings.clock = "24h";
  apps."com.whatsapp".name = "WhatsApp";
}
```

`nix build .#declaroidConfigurations.phone.config.build.yaml` writes the
YAML that declaroid reads; `config.build.bundle` is the device's APK bundle
(see [Nix bundles](nix-bundles.md)).

The Home Manager module installs them all as
`~/.config/declaroid/devices/<name>.yaml`, with a meta config over them as
the default config and their APKs as the default bundle:

```nix
programs.declaroid = {
  enable = true;
  configurations = inputs.self.declaroidConfigurations;
  # The checkout, so `declaroid lock` writes the lock files there.
  source = "${config.home.homeDirectory}/dotfiles";
};
```

`programs.declaroid.devices.<name>` takes the same options directly in the
Home Manager configuration.

## Options

Every top-level key of a [YAML config](config.md) is accepted. These have
types or a Nix-specific meaning:

| Option | Description |
|---|---|
| `device`, `store`, `enforce`, `grant_permissions`, `abi` | As in YAML, type-checked |
| `apps.<pkg>` | An `apps:` entry, keyed by package id; every app key works. `enable = false` leaves it out of the config. `apk` is an APK built by Nix that goes into the bundle |
| `modules.<id>` | A `modules:` entry, keyed by module id; `enable = false` leaves it out |
| `settings` | `clock` (`12h`/`24h`), `hostname`, `battery_percentage`, `charging_limit` (1 to 100 or `false`), `slow_charging`, `raw` (a list); other keys as in YAML |
| `yamlImports` | Absolute paths of YAML fragments for declaroid's own `imports:`, read when declaroid runs (`imports` is the module system's) |
| `lockFile` | A lock file whose APKs go into the bundle |
| `lockPath` | Where `declaroid lock` writes and `fetch` reads (YAML `lock_file:`). By default `lockFile`'s path in its source tree (`android/phone.lock.json`), relative to the checkout: the Home Manager module resolves it against `programs.declaroid.source`. Without a `lockFile` (or `source`) the lock file goes next to the config, which for a generated config is the read-only Nix store |
| `build.config`, `build.yaml`, `build.bundle`, `build.apks` | Read-only results |

`apps` and `modules` also take a list of entries, as in YAML. Both become
attribute sets, so definitions from several modules merge by package or
module id. The YAML lists them in that order (alphabetical), not in the
order of definition.

## Merging

Imports work like any module imports, with the module system's rules
instead of declaroid's YAML `imports:` rules:

- Two different values for a scalar (`store`, an app's `name`) are an error.
  A shared module sets defaults with `lib.mkDefault`; a device overrides
  with a plain value, or anything with `lib.mkForce`.
- An app or module defined in several modules is merged key by key, not
  replaced: a device can add `state.installed = false` to an app of a shared
  module without repeating it.
- Lists (`profiles`, `obtainium`, `settings.raw`) are concatenated.

## Converting YAML

`declaroid to-nix FILE` prints a YAML config as a module: `apps:` and
`modules:` keyed, `imports:` as module imports of the same paths with
`.nix`. With `--fragment` (for a shared file that devices import), the keys
that cascade from an import (`store`, `enforce`, `grant_permissions`,
`gplay_backend`, `abi`, `obtainium_auto_track`) become `lib.mkDefault`.
Comments stay next to their values. A meta config (`configs:`) has no module; the Home
Manager module writes one.

```sh
declaroid to-nix --fragment android/imports/base.yaml > android/imports/base.nix
declaroid to-nix android/phone.yaml > android/phone.nix
```

To check a conversion, compare the old and the new config after merging,
for example `declaroid diff` against the device with both, or the YAML
from `build.yaml` with `yq` sorted by package id.
