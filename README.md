<p align="center">
  <img src="assets/logo.svg" width="128" alt="declaroid logo">
</p>

<p align="center">
  <a href="https://build.brkn.lol/badge/declaroid"><img src="https://build.brkn.lol/badge/declaroid.svg" alt="circus"></a>
</p>

<h1 align="center">declaroid</h1>

<p align="center">
  Declarative Android app provisioning over adb: list the apps a device
  should have in YAML, and <code>declaroid apply</code> makes it so.
</p>

Re-provisioning a phone, a tablet or a test device should not mean hunting
down APKs and clicking through installs. declaroid reads one YAML file per
device, installs what is missing, skips what is there and can remove what
is not declared.

## Features

- **Six app sources**: Google Play (gplaydl or gplay-cli, anonymous or with an account), F-Droid and
  IzzyOnDroid and other F-Droid-format repos (fdroidcl), GitHub release assets, direct URLs and local APK
  files. See [Stores](docs/stores.md).
- **Plan before change**: `apply` shows what it will install and asks;
  `m` narrows the batch in an fzf picker. `--enforce` also uninstalls apps
  that are not in the config. See [Commands](docs/commands.md).
- **Configs that compose**: `imports:` shares app lists between devices,
  `configs:` applies a whole fleet, `if:` conditions entries on device
  properties, and devices are matched by model, codename or serial. See
  [Configuration](docs/config.md).
- **Root modules and Xposed**: installs APatch/Magisk modules, grants su to
  listed apps (`root.superuser`) and sets Vector/LSPosed module state and scope. See
  [Root modules and Xposed](docs/root-modules.md).
- **Android settings**: declare settings such as the clock format and ADB
  authorization timeout. See [Configuration](docs/config.md#android-settings).
- **Obtainium tracking**: registers GitHub apps in Obtainium so they keep
  updating. See [Obtainium](docs/obtainium.md).
- **F-Droid auto-updates**: F-Droid becomes the installer of record of the
  apps declaroid installs from F-Droid-format repos, so it updates them on
  its own; on a rooted device it also becomes a privileged system app. See
  [F-Droid auto-updates](docs/fdroid.md).
- **Nix bundles**: `declaroid lock` pins APKs to a URL and sha256 (Play
  apps to a version code and NAR hash); the flake's `lib.mkBundle` builds
  them with `fetchurl`, and `requireFile` for Play apps, which
  `declaroid fetch` adds to the store outside Nix. `apply` installs from the
  bundle. See [Nix bundles](docs/nix-bundles.md).
- **Device configs in Nix**: `lib.declaroidConfiguration` evaluates a
  device config as Nix modules (shared app lists as imports, typed options,
  merge conflicts at evaluation time) and writes the YAML; `declaroid
  to-nix` converts a YAML config. See
  [Device configs in Nix](docs/nix-configurations.md).
- **Search, add, download**: find a package id across stores, append it to
  the config or save its APK. See
  [Search, add and download](docs/search.md).

## Install

```sh
nix run github:pschmitt/declaroid -- --help
```

The flake also provides a Home Manager module (`programs.declaroid`),
which can declare the device configs themselves in Nix (see
[Device configs in Nix](docs/nix-configurations.md)).
Without Nix, put the script on `PATH` with its dependencies. See
[Install](docs/install.md).

## Quick start

```yaml
# ~/.config/declaroid/apps.yaml
device: redfin                    # codename, model or serial
store: gplay                      # default store for the apps below

apps:
  - name: Google Maps
    pkg: com.google.android.apps.maps
  - name: Aurora Store
    pkg: com.aurora.store
    store: fdroid
```

```sh
declaroid devices                 # list connected adb devices
declaroid diff                    # installed vs missing, no changes
declaroid apply                   # show the plan, confirm, install
```

[`apps.yaml.example`](apps.yaml.example) is a larger starting point, and
`declaroid generate-config` writes one from a device's installed apps.

## Documentation

| Topic | |
|---|---|
| [Install](docs/install.md) | Nix flake, Home Manager module, devices declared in Nix, manual install, shell completion |
| [Commands](docs/commands.md) | Commands, options, generating a config, plans, `--enforce` |
| [Configuration](docs/config.md) | Config resolution, `imports:`, `configs:`, device matching, users, permissions, `state:`, `if:` |
| [Stores](docs/stores.md) | Google Play, F-Droid, IzzyOnDroid, GitHub, URL, local files, caching |
| [Root modules and Xposed](docs/root-modules.md) | APatch/Magisk modules, su grants for apps, Vector/LSPosed modules and scope |
| [Obtainium](docs/obtainium.md) | Tracking GitHub apps in Obtainium |
| [F-Droid auto-updates](docs/fdroid.md) | Installer of record, privileged system app, F-Droid settings and repos |
| [Nix bundles](docs/nix-bundles.md) | `declaroid lock`, `lib.mkBundle`, `apply --bundle` |
| [Search, add and download](docs/search.md) | Finding package ids, adding apps, saving APKs |
| [Development](docs/development.md) | Dev shell, tests, CI |

## License

GPL-3.0-or-later. See [LICENSE](LICENSE).

The logo combines the [Nix snowflake](https://github.com/NixOS/nixos-artwork)
(CC-BY 4.0) and the [Android robot](https://developer.android.com/distribute/marketing-tools/brand-guidelines)
(Google, CC-BY 3.0).
