# declaroid

[![circus](https://build.brkn.lol/badge/declaroid.svg)](https://build.brkn.lol/badge/declaroid)

Declarative Android app provisioning. Define the apps you want on a device in
a YAML file, then `declaroid apply` fetches and installs them, `declaroid
uninstall` removes them, and already-installed apps are skipped automatically.

Apps can come from six sources:

- **Google Play**, via [gplaydl](https://github.com/rehmatworks/gplaydl)
  (anonymous authentication, no Google account needed)
- **F-Droid**, via [fdroidcl](https://github.com/Hoverth/fdroidcl)
- **IzzyOnDroid**, also via fdroidcl, through an isolated fdroidcl config so
  it never mixes into a plain `store: fdroid`
- **GitHub releases**, downloaded directly from a repo's release assets
  (à la [Obtainium](https://github.com/ImranR98/Obtainium))
- **A direct URL**, downloaded with a plain `curl`
- **Local APK files** already on disk

## Why

Re-flashing or re-provisioning an Android device (a spare phone, a tablet, a
test device) shouldn't mean manually hunting down APKs and clicking through
installs one by one. Declare what you want once, run `declaroid apply`.

## Example

```yaml
# ~/.config/declaroid/apps.yaml
device: redfin
store: gplay

apps:
  - name: DB Navigator
    pkg: de.hafas.android.db

  - name: Google Maps
    pkg: com.google.android.apps.maps

  - name: Aurora Store
    pkg: com.aurora.store
    store: fdroid

  - name: JollyFin
    pkg: dev.pschmitt.jollyfin
    store: github
    repo: pschmitt/jollyfin
    asset: 'phone-libre-arm64-v8a-release\.apk$'
```

```console
$ declaroid apply
INF Target device: Pixel_5 (redfin) at 10.5.0.110:43411
Install plan for 10.5.0.110:43411: 3 app(s) to install (1 already installed)
  Google Maps (com.google.android.apps.maps) [gplay]
  Aurora Store (com.aurora.store) [fdroid]
  JollyFin (dev.pschmitt.jollyfin) [github]
Install these 3 app(s) on 10.5.0.110:43411? [y/N/m] y
INF Installing Google Maps (com.google.android.apps.maps) [gplay]
OK Google Maps (com.google.android.apps.maps) installed
INF Installing Aurora Store (com.aurora.store) [fdroid]
OK Aurora Store (com.aurora.store) installed
INF Installing JollyFin (dev.pschmitt.jollyfin) [github]
OK JollyFin (dev.pschmitt.jollyfin) installed
OK All apps processed successfully
```

Answering `m`/manual instead of `y` at any install/uninstall/`--enforce` prompt
opens an `fzf` multi-select over that plan's apps/modules, letting you install
or uninstall only some of them instead of all-or-nothing (Tab to toggle,
Enter to confirm, Esc to cancel and skip the whole batch).

See [`apps.yaml.example`](./apps.yaml.example) for a copy-pasteable starting
point.

## Installation

### Nix flake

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

### Home Manager module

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

### Manually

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

## Usage

```console
$ declaroid COMMAND [OPTIONS]
```

### Commands

| Command | Description |
|---|---|
| `apply` | Download (if not already cached) and install configured apps and root modules (shows a plan, prompts to confirm) |
| `uninstall` | Uninstall configured apps (no download) |
| `diff` | Show which configured apps are installed vs missing, no changes made (`--full`: also list device apps not in the config) |
| `modules` | Show configured root modules (APatch/Magisk) vs what's on the device, read-only (`--full`: also list device modules not in the config; `apply` actually installs a missing one) |
| `search QUERY` | Search Google Play and/or F-Droid; no device or config needed |
| `add QUERY` | Search, then append the picked app to the config (fzf picker if more than one match) |
| `download QUERY`, `dl`, `fetch` | Search, then download the picked app's APK(s) to `-o`/`--output` (default: `.`); no device or config needed |
| `devices`, `list` | List connected adb devices (serial, model, codename, connection) |
| `clear-cache [PKG...]` | Remove cached APK downloads, all of them or just the given package(s) |
| `generate-config`, `dump` | Print a YAML config seeded from what's installed on a device |

### Options

| Flag | Applies to | Description |
|---|---|---|
| `-c, --config FILE` | all | Path to the apps YAML config |
| `-d, --device QUERY` | all | Target device (see [device matching](#device-matching)) |
| `-k, --dry-run, --dryrun` | all | Print what would happen instead of doing it (apply/uninstall/clear-cache: what would be installed/removed; `add`: the YAML entry instead of writing it; `download`: what would be downloaded; `generate-config` with `-o`: print instead of writing the file). No-op on commands that are already read-only (`devices`/`diff`/`modules`/`search`) |
| `-f, --force-download` | apply, download | Re-download even if a cached copy exists (gplay only for `download` -- fdroid/izzyondroid cache on fdroidcl's own terms) |
| `-b, --bundle DIR` | apply | Install apps that have a `DIR/<pkg>.apk` from there instead of their store, e.g. a bundle built by `lib.mkBundle` (default: `$DECLAROID_BUNDLE`) |
| `--enforce` | apply | Also uninstall device apps that aren't in the config (prompts once per device); same as config `enforce: true` |
| `-g, --grant, --grant-permissions` | apply | Pass `-g` to `adb install`/`install-multiple`, granting every runtime permission at install time instead of prompting later (gplay/github/url/local only, no-op for fdroid/izzyondroid); same as config `grant_permissions: true` |
| `--reboot` | apply | Reboot the target device(s) at the end if any module(s) were installed (no-op otherwise) |
| `-y, --yes, --noconfirm, --no-confirm` | apply, apply --enforce, uninstall, clear-cache | Skip the confirmation prompt. Apply's app/module install/uninstall/`--enforce` prompts also accept `m`/manual (`[y/N/m]`), which opens an fzf multi-select to narrow the batch down to specific apps/modules instead of all-or-nothing (requires `fzf`) |
| `-v, --verbose` | apply | Also log each already-installed app as it's skipped, instead of just a count in the plan |
| `-o, --output FILE\|DIR` | generate-config, download | generate-config: write to FILE instead of stdout; download: DIR to save the APK(s) in (default: `.`) |
| `--system` | generate-config | Include system apps too (default: third-party only) |
| `--no-labels, --fast` | generate-config | Skip app name resolution, use the package id instead |
| `-j, --jobs N` | generate-config | Resolve up to N app names in parallel (default: 6) |
| `--full` | diff, modules | Also list device apps/modules that aren't in the config, as `extra` |
| `--root-framework apatch\|magisk` | apply, modules, generate-config | Force which root framework to use instead of the config's `root.framework`/auto-detection |
| `--store gplay\|fdroid\|izzyondroid\|any` | search, add, download | Which store(s) to search (default: `any`; `izzyondroid` is opt-in, not part of `any`) |
| `-l, --limit N` | search, add, download | Max results per store (default: 10) |
| `--sort-by KEY` | diff, devices | Sort output case-insensitively. diff: `name` (default) or `pkg`. devices: `serial` (default), `model`, `codename`, or `connection` |
| `--bulk, --all-devices, --all` | all | Target every matching device instead of erroring out on ambiguity |
| `-h, --help` | all | Show help |

### Generating a config from an existing device

Already have a phone set up the way you want and just want a starting
`apps.yaml`? `generate-config` lists installed packages (`pm list packages`,
third-party only by default) and writes one app entry per package:

```console
$ declaroid generate-config --device redfin -o ~/.config/declaroid/apps.yaml
```

App names are read from each APK's `application-label` via
[`aapt2`](https://developer.android.com/tools/aapt2) (part of nixpkgs'
`aapt` package -- the Nix-built `declaroid` has it out of the box). This
means pulling every app's `base.apk` off the device, which is slow for large
apps and adds up across a big app list, so:

- resolution runs in parallel, up to `-j`/`--jobs` apps at a time (default 6)
- results are cached under `${XDG_CACHE_HOME:-$HOME/.cache}/declaroid/<package-id>/`
  (the same place APK downloads are cached), so re-running `generate-config`
  later is instant for any app it already resolved a name for --
  `declaroid clear-cache [pkg]` clears this too
- pass `--no-labels`/`--fast` to skip resolution entirely and just use the
  package ID as the name (also the automatic fallback if `aapt2` isn't
  installed)

Rename whatever comes out wrong or unhelpful. Apps are written out sorted by
this resolved name, case-insensitively (falling back to the package ID, same
as above, wherever a name couldn't be resolved) -- with `--no-labels`/
`--fast`, that's the same as sorting by package ID, since that's what the
name is in that case.

`store` is guessed from each app's installer attribution
(`pm list packages -i`):

| Installer | Detected store |
|---|---|
| `com.android.vending` | `gplay` |
| `org.fdroid.fdroid` | `fdroid` |
| anything containing `obtainium` | `github`, but Obtainium doesn't expose which repo it used |
| anything else (`com.google.android.packageinstaller`, `null`, a browser, ...) | unknown -- there's no way to tell `local`/`fdroid`/`github` apart from this alone |

Since `gplay` is overwhelmingly the common case, the generated config sets
it as the top-level default (`store: gplay`) and only gives an app its own
`store:` line when it differs from that.

Reinstalling from this config as-is would fail for the last two cases (no
`repo` to fetch, or no `store` at all), so those entries are written out
**commented out**, with a `# TODO: ...` line explaining why right above
them -- fill in the missing piece and uncomment to include them.

Each app also gets a `profile:` (see [Android user/profile targeting](#android-userprofile-targeting))
if it's installed anywhere other than just the device's current profile:
`generate-config` enumerates every profile (`pm list users`) and checks
each app against all of them, so a secondary profile doesn't need to be
"the" other one -- if a device somehow has three or more, an app installed
in more than one (but not literally all) still gets `profile: all`, since
that's the closest value expressible via a single `--user` flag.

A small denylist filters out GMS/AOSP system plumbing that routinely leaks
into `pm list packages -3` ("third-party") because it's been updated via the
Play Store at some point (`com.google.android.gms`, `com.android.vending`
itself, Android Device Policy, Safety Core, and similar background
components -- see `is_system_plumbing_pkg` in the script). It's a
best-effort list, not exhaustive; extend it if something obviously-not-an-app
shows up in your output. Pass `--system` to include system apps in the scan
in the first place (the denylist still applies on top of that).

Review the output before using it either way -- this is a starting point,
not a guarantee.

### Config resolution

In order:

1. `--config FILE`
2. `$DECLAROID_CONFIG`
3. `${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/apps.yaml`

### `imports:` -- sharing apps/modules across config files

Running one config per device is natural, but the `apps:`/`modules:` lists
tend to repeat a lot between them. `imports:` pulls in other config file(s)
to cut down on that:

```yaml
# px5.yaml
device: redfin
store: gplay
imports:
  - common-apps.yaml
  - common-modules.yaml

apps:
  - name: Camera
    pkg: com.google.android.GoogleCamera
```

```yaml
# common-apps.yaml -- just a fragment, no device:/store:/etc of its own
apps:
  - name: WhatsApp Messenger
    pkg: com.whatsapp
```

Paths are relative to the file that references them. Each import's
`apps:`/`modules:`/`profiles:`/`obtainium:` entries are merged in first (in
listed order), then the file's own. `modules:`/`profiles:`/`obtainium:` are
pure concatenation -- listing the same module/profile/obtainium repo in both
a shared file and the device file gives you two rows, not one. `apps:` is
the one exception: entries are deduped by `pkg`, last occurrence wins
outright (replacing every earlier one, not just adding alongside it) -- so a
device's own `apps:` entry for a `pkg` it also gets from an import (e.g. its
own `state: {installed: false}`) actually overrides the imported one,
instead of producing two contradictory rows for the same app. An import can
itself have its own `imports:` (resolved recursively), and a cycle is
detected and rejected rather than hanging.

`enforce:`/`grant_permissions:`/`store:` cascade in differently -- as a
scalar override, not a concatenation: the importing file's own value wins
if it sets the key at all, otherwise the last import in the list that
sets it does. This is what lets a shared `imports/base.yaml` carry a
default like `enforce: true` for every device that imports it, without
repeating it in every device file:

```yaml
# imports/base.yaml
store: gplay
enforce: true
grant_permissions: true
```

```yaml
# px5.yaml
imports:
  - imports/base.yaml
# no store:/enforce:/grant_permissions: of its own -- inherits all three
```

Every other top-level key (`device:`, `adb:`, `root:`, `profile:`) only
ever comes from the file you actually pointed `--config`/`-c` at -- a
shared fragment is just a library of apps/modules/obtainium repos (plus,
optionally, `enforce:`/`grant_permissions:`/`store:` defaults), not a
device template of its own.

This only applies to `apply`/`uninstall`/`diff`/`modules` -- `add` and
`download` always read (and `add` writes) the file you point them at
exactly as it is on disk, with no merging. Concretely: `add`'s
already-in-config duplicate check only looks at that one file's own
`apps:`, not anything pulled in via `imports:` -- a known limitation, not
an oversight.

### `configs:` -- applying several device configs in one invocation

`imports:` merges shared fragments *into* one device's config. `configs:`
is the opposite kind of composition: a *meta-config* that lists other
complete, independent device configs to run, one after another, in a
single `apply`/`uninstall`/`diff`/`modules` invocation -- each one resolving
its own `device:`, `apps:`, `imports:`, `root:`, everything, exactly as if
you'd pointed `--config` at it directly:

```yaml
# all.yaml
configs:
  - px5.yaml
  - zf10.yaml
  - mp4.yaml
```

```console
$ declaroid apply -c all.yaml
```

Every other CLI flag you pass (`-y`, `--enforce`, `-v`, `-d`, ...) is
forwarded to every listed config unchanged -- `-c`/`--config` itself is the
only one that's per-leaf. A config with `configs:` must not also set
`apps:`/`device:` of its own -- it's purely a fan-out list, never merged
with anything, so mixing the two is rejected as a config error rather than
silently picking one. Paths are relative to the file that references them,
same as `imports:`; a listed config may itself be another meta-config
(resolved recursively), and a cycle is detected and rejected the same way
`imports:` cycles are.

One listed config failing (a device that's not connected, a download that
errors out, ...) does not stop the rest from running -- every leaf always
runs, and the command's own exit status reflects whether *any* of them
failed, mirroring how `--bulk` already keeps going across multiple matched
devices within a single config rather than aborting on the first one.

`apply`'s F-Droid/IzzyOnDroid index refresh happens at most once per
invocation, not once per leaf -- even if several leaves configure `store:
fdroid`/`store: izzyondroid` apps, only the first one triggers `fdroidcl
update`/the IzzyOnDroid equivalent; the rest reuse that same refresh.

A meta-config *is* allowed to set `enforce:`/`grant_permissions:`/
`store:`/`obtainium_auto_track:` itself -- the same four scalars
`imports:` already cascades (see above) -- as a fleet-wide default every
listed config inherits unless it (or one of its own `imports:`) sets that
key itself:

```yaml
# all.yaml
enforce: true
configs:
  - px5.yaml
  - zf10.yaml
  - mp4.yaml
```

```yaml
# zf10.yaml -- opts out of the fleet-wide enforce: true above
enforce: false
imports:
  - imports/adb.yaml
  - imports/apps.yaml
  # ...
```

Priority, highest first: the leaf's own top-level value, then the last of
its own `imports:` that sets the key, then the meta-config's value --
so `zf10.yaml`'s own `enforce: false` above wins regardless of what
`all.yaml` or anything `zf10.yaml` imports says. Only the meta-config you
actually pointed `--config`/`$DECLAROID_CONFIG` at is considered, even
when one of its `configs:` entries is itself another meta-config -- a
nested meta-config's own scalar keys are not cascaded.

### Device matching

Declaroid resolves a target device in this order: `--device`,
`$TARGET_DEVICE`, `.device` in the config. Whatever value it finds is matched
as a **case-insensitive substring** against every connected device's serial,
USB path, product, model, and codename (as reported by `adb devices -l`) --
so `redfin`, `clover`, part of a serial, or an IP address all work, and it
doesn't need to be an exact match.

- **Exactly one match** → that device is used.
- **Multiple matches** → first collapsed down to one per *real* physical
  device (see below), then: if that leaves exactly one, it's used with no
  further prompting; otherwise declaroid errors out and lists what matched,
  unless `--bulk`/`--all-devices`/`--all` is given, in which case *every*
  matching device is targeted (apply/uninstall runs once per device).
- **No query at all** (nothing set via flag, env, or config) and more than
  one device connected → you're prompted interactively to pick one, unless
  `--bulk` is given, in which case every connected device is targeted.
- **No query and exactly one device connected** → that device is used, no
  prompt.

For a *network* adb connection, the "serial" `adb devices -l` reports is
really just the connection endpoint (an IP:port or hostname:port), not the
device itself -- the same physical device can be simultaneously reachable
through more than one such endpoint (a raw IP and a mDNS `.lan` hostname
both connected at once to the same tablet is a real, observed case, not a
hypothetical). Whenever more than one candidate matches, declaroid checks
each one's actual hardware serial (`getprop ro.serialno`, falling back to
`ro.boot.serialno`) and collapses duplicates down to a single entry before
doing anything else -- so a device reachable two ways doesn't get every
apply/uninstall/diff/modules step run twice against it, and doesn't
force `--bulk`/a more specific query just because of how it happens to be
connected right now.

If no device is connected at all, or none match, and the config sets
`adb.start_cmd`, that command is run once (via `bash -c`) and device
resolution is retried exactly once more:

```yaml
adb:
  start_cmd: "zhj adb::connect px5.lan"
```

Useful for a wireless-adb device that isn't reliably already connected --
`start_cmd` can be anything (`adb connect host:port`, a wrapper script, a
Home Assistant/Tasker trigger to enable wireless adb first, ...). No further
retries beyond the one: if it still doesn't resolve, this fails the same way
it would without a `start_cmd` configured at all.

The teardown mirror: set `adb.auto_stop: true` and `adb.stop_cmd` to run a
command once a command's real device work is done, e.g. to disconnect
wireless adb again afterward:

```yaml
adb:
  start_cmd: "zhj adb::connect px5.lan"
  auto_stop: true
  stop_cmd: "adb disconnect px5.lan:5555"
```

Applies to `apply`, `uninstall`, `diff`, and `modules` -- whichever command
actually resolved a device via the config. `stop_cmd` is best-effort: a
failing one only logs, it never fails the command itself. `auto_stop`
defaults to `false`, so plain `start_cmd` without it never disconnects
anything on its own.

### Android user/profile targeting

If a device has more than one Android user profile -- a Work Profile, a
profile created by something like [Island](https://github.com/oasisfeng/island),
a second full user account -- `adb install`/`install-multiple` without an
explicit `--user` were observed behaving inconsistently on a real device:
not reliably "the current profile", not reliably "all profiles", and not
even consistent with each other for the same app. So declaroid always
resolves a target explicitly rather than relying on that default:

1. The per-app `profile:` (or the top-level default) from the config, if set
   -- a user id (e.g. `0`), or the literal `all` or `current` (passed
   straight through to `adb`/`fdroidcl`'s own `--user`/`-user` flag,
   unvalidated).
2. Otherwise, the device's current profile as reported by
   `adb shell am get-current-user` -- normally the personal/parent profile,
   even when a secondary profile happens to be more "active" in some sense.
3. If that can't be determined either (no multi-user support, a transient
   adb hiccup), no `--user` is passed at all -- whatever the device's own
   default install behavior is.

**This never defaults to `all` on its own.** Installing into every profile
is an explicit opt-in (`profile: all`), not something that happens because
you didn't configure anything.

fdroidcl has its own `-user` flag (and its own "current user" default when
it's not given), so `store: fdroid` respects `profile:` too. `uninstall`
doesn't pass `--user` at all -- it removes the app from wherever it's
actually installed, on the theory that "uninstall X" should mean X is gone,
not "gone from one specific profile, possibly still present in another."

### Root modules (APatch/Magisk)

`declaroid modules` shows which configured root modules -- [APatch](https://github.com/bmax121/APatch)
APModules or [Magisk](https://github.com/topjohnwu/Magisk) modules, same
on-disk format for either -- are actually installed/enabled on the device,
read-only:

```console
$ declaroid modules
INF Target device: Pixel_5 (redfin) at 10.5.0.110:42539
NAME                          ID              VERSION          ENABLED  STATUS
Play Integrity Fix [INJECT]   playintegrityfix  v4.7-1-inject-s  yes      installed
Tricky Store                  tricky_store      v1.4.1           yes      installed
```

`--full` also lists installed-but-unconfigured modules as `extra`, same as
`diff --full` does for apps. `modules` itself never installs/enables/
disables/uninstalls anything -- it's read-only drift reporting, exactly
like `diff` is for apps. All of that lives in `apply` instead, the same
split apps already have:

- Installs any configured module that isn't already present (a plan
  first, then a confirmation prompt, skippable with
  `-y`/`--yes`/`--noconfirm`/`--no-confirm`, previewable with `--dry-run`).
- Converges `state.disabled:` by touching/removing the module's own
  `disable` marker file (`/data/adb/modules/<id>/disable`) -- present to
  disable, absent to enable, checked/changed even for an
  already-installed module, not just a freshly-installed one (same
  "install it, then disable" reasoning apps' `state.disabled:` uses).
- `state.installed: false` uninstalls it (own plan+confirm step, same as
  apps) by touching its `remove` marker file
  (`/data/adb/modules/<id>/remove`) -- the actual directory deletion is
  Magisk/APatch's own job, done during next boot, not something declaroid
  does directly (an outright `rm -rf` against a mounted module isn't
  safe, and isn't how either framework expects removal to happen).
- `apply --enforce` also uninstalls (same `remove` marker) any
  device-installed module with no matching `id:` entry anywhere in the
  config, the same "anything undeclared" semantics `--enforce` already
  has for apps -- minus a small denylist (`is_module_plumbing_id` in the
  script, the module-side equivalent of apps' GMS/AOSP one above) for
  auto-generated companion modules a user would never configure directly,
  currently just Zygisk Next's own `zn_magisk_compat` shim. Without it,
  `--enforce` would uninstall it and Zygisk Next would just recreate it
  the next time it runs, forever. `modules --full` applies the same
  denylist to its own `extra` reporting.

**Every module state change -- install, removal, enable, disable -- only
takes effect on next boot for both frameworks**: `apply` doesn't reboot
the device for you either, so a `WRN ... module(s) changed -- reboot the
device(s) for changes to take effect` reminder is printed instead. Pass
`--reboot` to turn that reminder into an actual reboot once the run
finishes -- only of the device(s) that actually had a module change this
run, not every device `--bulk`/`--all-devices` targeted (a no-op if none
did).

Config schema:

```yaml
root:
  enabled: true|false   # optional; false skips root entirely, no auto-detection
                         # attempted. Omit to auto-detect whether the device has
                         # APatch or Magisk at all.
  framework: apatch|magisk  # optional; skips auto-detection if you already know.
                             # --root-framework overrides both of these, for a
                             # single invocation (also works with generate-config
                             # and apply).
modules:
  - id: <module id>       # matches the module's module.prop id= field
    name: <display name>   # optional, cosmetic only
    source: github|url|local  # optional, defaults to github -- where `apply`
                               # fetches the module zip from
    repo: <owner>/<repo>        # required when source is github
    asset: <regex>               # (github only) selects the release zip;
                                  # default '\.zip$', same multi-asset caveat
                                  # as apps' asset: (see below)
    url: <http(s) URL>            # required when source is url
    path: <file, glob, or dir>     # required when source is local
    state:
      installed: false             # optional; uninstall (remove marker) if
                                     # present, skip installing if not -- same
                                     # semantics as apps' state.installed:
      disabled: true                # optional; disable (marker file) if
                                      # installed -- same semantics as apps'
                                      # state.disabled:
```

Framework detection (when `root.framework` isn't set) probes the device
directly for the `apd`/`magisk` CLI binary through a root shell, not for
either framework's own app package -- Magisk supports hiding/repackaging
its manager app specifically to evade exactly that kind of check (confirmed
against a real device: Magisk fully installed and running, `pm list
packages com.topjohnwu.magisk` found nothing).

`generate-config` picks this up automatically too: if a framework is
detected, the generated config gets a `root:` section and a `modules:`
list seeded from whatever's actually installed (skipped entirely for a
non-rooted device -- no empty `root:`/`modules:` clutter).

```console
$ declaroid apply
INF Target device: MI_PAD_4 (clover) at 10.5.0.159:37819
OK Nothing to install on 10.5.0.159:37819 (30 already installed)
Module install plan for 10.5.0.159:37819: 1 module(s) to install
  Play Integrity Fix [INJECT] (playintegrityfix) [github]
Install these 1 module(s) on 10.5.0.159:37819? [y/N/m] y
INF Installing module Play Integrity Fix [INJECT] (playintegrityfix) [github]
INF Using latest release for KOWX712/PlayIntegrityFix
INF Downloading PlayIntegrityFix_v4.7-1-inject-s.zip
OK Play Integrity Fix [INJECT] (playintegrityfix) installed
OK All modules processed successfully
WRN 1 module(s) changed -- reboot the device(s) for changes to take effect
```

### `xposed:` -- Xposed module state and scope (Vector/LSPosed)

An app that is an Xposed module can declare whether it's enabled and which
apps it hooks. `apply` converges both through the CLI of the
[Vector](https://github.com/JingMatrix/Vector) framework (LSPosed's
successor, installed as the `zygisk_vector` root module), as root:

```yaml
apps:
  - name: "Enable Screenshot"
    pkg: io.github.lsposed.disableflagsecure
    store: github
    repo: LSPosed/DisableFlagSecure
    xposed:
      scope: [system, com.android.systemui]   # pkg or pkg/USER (default 0)
```

- `xposed:` enables the module; `xposed.enabled: false` disables it.
- `xposed.scope` replaces the module's whole scope with this list (`system`
  is the System Framework); `[]` clears it. Without `scope:` the scope is
  left alone.
- Changes are made only where the device differs, and count like module
  changes: a reboot applies them (`--reboot`, or the reminder at the end).
- An app Vector doesn't list as a module yet (just installed, or not a
  module) is reported and skipped; the next `apply` picks it up.
- Without root (`root.enabled: false`) or without Vector's CLI
  (`/data/adb/lspd/cli`), `xposed:` settings are skipped with a warning.

### `obtainium:` -- tracking repos in the Obtainium app

[Obtainium](https://github.com/ImranR98/Obtainium) tracks apps installed from
outside an app store (GitHub releases, direct URLs, ...) and checks them for
updates. It keeps one JSON file per tracked app under its own scoped-storage
`app_data` directory on the device -- `apply` can seed that directly, so a
config can declare "Obtainium should be tracking this repo" the same way it
declares apps/modules:

```yaml
obtainium:
  - pkg: com.kieronquinn.app.smartspacer
    url: "https://github.com/KieronQuinn/Smartspacer"
```

**Root is not actually required for this**, despite scoped storage
normally locking `Android/data/<pkg>` to the owning app's own UID -- plain
`adb shell` is, by stock Android default, already a member of the same
group that owns this directory (`sdcard_rw`/`ext_data_rw`), and the
directory's own setgid bit makes any file it creates there inherit that
group automatically. Confirmed live against a real non-rooted device: no
`su`, no `run-as` (which outright refuses on a production build --
"package not debuggable"), just a plain `adb shell`/`adb push`, and
Obtainium picked the seeded entry up immediately. Root is still *used*
when available (a marginally more precise write, `chown`'d to the app's
own exact UID) but this now works the same either way.

It's an **error** (apply exits non-zero) if neither `dev.imranr.obtainium`
nor `dev.imranr.obtainium.fdroid` is installed on the device -- make sure
your config also installs Obtainium itself as a regular `apps:` entry (or
via an import) if it declares `obtainium:` entries.
`apply` only ever adds missing entries -- an already-tracked `pkg` is left
untouched, so re-running is a no-op. The JSON written is the minimal shape
Obtainium's own `App.fromJson` accepts (id/url/author/name/additionalSettings
-- everything else has an in-app default), not a full vendored copy of its
internal state, so this stays a thin pointer rather than a second source of
truth for the metadata Obtainium tracks on its own (`latestVersion`,
`apkUrls`, etc).

Declaring a repo here never installs the app itself -- that's what `apps:`
is for, same as any other app. `obtainium:` only ever writes Obtainium's
own tracking pointer; if a tracked app isn't actually installed on the
device, it stays that way (`apply` doesn't side-load it, and won't remove
it from Obtainium's tracking either). A tracked pkg does count as
"configured" for `--enforce`/`diff` purposes even without a matching
`apps:` entry, though -- otherwise `--enforce` would see it as an
unrecognized app and offer to uninstall it right out from under Obtainium.

There is no way to force Obtainium to fetch/refresh a newly-seeded entry's
metadata immediately -- it only happens the next time the app is opened, or
via its own ~15 minute background check. Obtainium exposes no headless
"check now" mechanism (only interactive deep-links that require a
confirmation tap), so this is a real, permanent limitation rather than
something declaroid works around.

An optional `settings:` map is merged into that entry's `additionalSettings`
(Obtainium's own per-app config -- track-only vs auto-update, prerelease
inclusion, asset filters, etc; see Obtainium's own UI for the available
keys):

```yaml
obtainium:
  - pkg: org.breezyweather
    url: "https://github.com/breezy-weather/breezy-weather"
    settings:
      trackOnly: true
```

`settings:` keys are Obtainium's own upstream setting names, used verbatim
(see Obtainium's own "Add App"/per-app settings UI for what's available) --
deliberately not translated into a declaroid-specific vocabulary, which
would just be another thing to keep in sync as Obtainium adds or renames
settings over time. `includePrereleases: true` is a common one: needed for
a repo whose only release(s) are marked prerelease on GitHub, since
Obtainium otherwise ignores those entirely by default -- confirmed for a
real repo whose sole release ships under the tag `latest` but with GitHub's
own `prerelease` flag set to `true`, surfacing as Obtainium's own "Could
not find a suitable release" error and no other symptom:

```yaml
obtainium:
  - pkg: dev.pschmitt.jollyfin
    url: "https://github.com/pschmitt/jollyfin"
    settings:
      includePrereleases: true
```

#### `obtainium_auto_track:` -- tracking every `store: github` app automatically

Rather than listing every GitHub-sourced app under `obtainium:` by hand,
set the top-level `obtainium_auto_track: true` to have `apply` track all of
them automatically -- as if each had its own `obtainium:` entry (repo URL
derived from that app's `repo:`, no `settings:`):

```yaml
obtainium_auto_track: true
```

Override it for one specific app with its own `obtainium: true`/`false` --
`true` tracks that app even with the top-level default off; `false` excludes
it even with the default on:

```yaml
apps:
  - name: "JollyFin"
    pkg: dev.pschmitt.jollyfin
    store: github
    repo: "pschmitt/jollyfin"
    obtainium: false   # e.g. already tracked with custom settings: below
```

An app that also has its own explicit `obtainium:` list entry is never
duplicated -- that entry (with whatever `settings:` it carries) always wins
over an auto-derived one for the same `pkg`, regardless of
`obtainium_auto_track:`/the app's own override. `obtainium_auto_track:`
cascades in from `imports:` the same way `enforce:`/`grant_permissions:`/
`store:` do (see the `imports:` section above).

### Stores

Each app entry has a `store`, defaulting to whatever the top-level `store:`
key says (which itself defaults to `gplay` if omitted entirely).

#### `gplay` (default)

Uses `gplaydl download <pkg> -o <cache-dir>` to fetch the base APK plus any
split APKs, then `adb install-multiple`. gplaydl has a quirk where apps
without a real Play Asset Delivery pack still get a `-asset.apk` file that's
byte-identical to the base APK -- declaroid detects and skips exact
duplicate splits by checksum before installing, so this doesn't cause
`INSTALL_FAILED_INVALID_APK: Split null was defined multiple times`.

If an app has no splits left after deduping (just the base APK), it's
installed with `adb install -i com.android.vending` instead of
`install-multiple`, so a later `generate-config` run correctly recognizes it
as `gplay` (see [Generating a config](#generating-a-config-from-an-existing-device)).
This isn't done for split installs: `adb install-multiple -i ... ` was
tested against a real device and reliably hangs rather than erroring.

#### `fdroid`

Uses `fdroidcl install <pkg>` against the target device (via `$ANDROID_SERIAL`,
which is how fdroidcl itself picks a device). declaroid runs `fdroidcl update`
once per `apply` invocation if any configured app uses this store.
fdroidcl manages its own APK cache; declaroid doesn't wrap it in its own
cache directory.

#### `izzyondroid`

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

#### `github`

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

#### `url`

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

#### `local`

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

### Caching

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

### `lock` and Nix bundles: fetching APKs once, with Nix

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

### `search`: finding a package id

Don't know an app's package id yet (needed for `pkg:` in the config)?
`declaroid search QUERY` looks it up on Google Play and/or F-Droid -- no
device or config required:

```console
$ declaroid search whatsapp --store gplay
NAME                 PKG            STORE
WhatsApp Messenger   com.whatsapp   gplay
```

Both stores' results are merged into a single table, like `devices`/`diff`
-- rendered with [tsvtool](https://github.com/pschmitt/tsvtool) if it's on
`$PATH`, falling back to `column -t` otherwise (same as `devices`/`diff`).
Redirecting/piping it (`declaroid search whatsapp | cut -f2`) still gets
plain, scriptable TSV: color and the hyperlink below turn off automatically
whenever stdout isn't a terminal (same as `NO_COLOR`).

In an interactive terminal, STORE is colored and the NAME column is an
[OSC 8 hyperlink](https://gist.github.com/egmontkob/eb114294efbcd5adb1944c9f3cb5feda)
to the store listing (supported by kitty, wezterm, iTerm2, and VTE-based
terminals like foot/gnome-terminal) -- the app name is the clickable text,
there's no separate URL column.

`--store` picks `gplay`, `fdroid`, `izzyondroid`, or `any` (default). `any`
means gplay + fdroid -- `izzyondroid` is a separate, explicit opt-in (see
[the izzyondroid store](#izzyondroid) for why), not folded into `any`.
`-l`/`--limit` caps results *per store* (default 10), so `--store any -l 10`
can return up to 20 rows total. Google Play search comes from `gplaydl
search`, which has no version info to offer; F-Droid/IzzyOnDroid search
comes from `fdroidcl search`, which does a fuzzy full-text match against
name/summary/description (a query like "whatsapp" can surface apps that
just mention it, not just apps named it).

All stores are searched case-insensitively. Google Play's search is
case-insensitive on its own; fdroidcl's isn't (its query is a regexp
matched case-sensitively by default), so declaroid prefixes it with the
Go regexp `(?i)` flag.

### `add`: search, then append to the config

`declaroid add QUERY [--store ...] [-c FILE]` runs the same search as
`declaroid search`, then appends the result you pick to the config's
`apps:` list:

```console
$ declaroid add whatsapp --store gplay
INF Searching Google Play for "whatsapp"
INF Found: WhatsApp Messenger (com.whatsapp) [gplay]
OK Added WhatsApp Messenger (com.whatsapp) to ~/.config/declaroid/apps.yaml
```

If exactly one match is found, it's added directly (no prompt). With more
than one match, an [fzf](https://github.com/junegunn/fzf) picker opens: the
list shows name/pkg/store per candidate, and the preview pane shows the
app's info plus the exact YAML that would be appended, colored/bold/italic.
Esc cancels without changing anything.

The append itself is a structural `yq` edit (`.apps += [...]`), not a
text-based insert -- verified against real, hand-commented, `generate-config`-produced files that it leaves every other byte of the file
untouched (header comments, `profiles:`, commented-out `# TODO` entries all
survive). If the picked package is already in the config, `add` skips it
(`SKP ... already in ...`) rather than adding a duplicate entry. The new
entry's `store:` is only written out if it differs from the config's
top-level default (same convention as `generate-config`).

Pass `--dry-run`/`-k`/`--dryrun` to print the YAML entry that would be
appended to stdout instead of actually writing it to the config file.

### `download`/`dl`/`fetch`: search, then save the APK(s)

`declaroid download QUERY [--store ...] [-o DIR]` runs the exact same
search+pick as `add` (same fzf picker, just with a "will download to DIR"
preview instead of "will append to config"), but saves the actual APK
file(s) locally instead of writing a config entry -- no device, and no
config file, needed at all:

```console
$ declaroid download whatsapp --store gplay -o ~/Downloads
INF Searching Google Play for "whatsapp"
INF Found: WhatsApp Messenger (com.whatsapp) [gplay]
INF Downloading com.whatsapp
OK base.apk -> /home/user/Downloads/
```

`gplay` downloads go through the same cache as `apply` (`-f`/
`--force-download` bypasses it the same way too) and may drop more than one
file (base + split APKs) -- every `*.apk` found in the cache dir is copied
out. `fdroid`/`izzyondroid` downloads go through `fdroidcl download`
directly (no adb/device involvement at all, confirmed: it only tries to
detect a connected device to pick the best-matching variant, and silently
skips that if none is found) -- always a single file, and `-f`/
`--force-download` has no effect there since fdroidcl does its own
download caching internally. `-o`/`--output` defaults to the current
directory, and is created if it doesn't exist yet. `github`/`local`/`url`
apps are never reachable here, same as `search`/`add` -- those stores are
never searched, only hand-configured.

Pass `--dry-run`/`-k`/`--dryrun` to print what would be downloaded and
where, without actually downloading anything.

### Table output

`declaroid devices`, `declaroid diff`, and `declaroid search` all render as
a table: using [tsvtool](https://github.com/pschmitt/tsvtool) if it's on
`$PATH`, falling back to `column -t` (with a bolded header) otherwise.
`diff` additionally colors `installed` green, `missing` yellow, `disabled`
cyan, `unwanted` red, `removed` green, and (with `--full`) `extra` red;
`search` colors the STORE column. Both are colored
*after* handing off to tsvtool/`column -t`, not before, so alignment is
never thrown off by invisible color codes. `search` is the one exception
that needs color/links embedded *before* rendering (each row's OSC 8
hyperlink points at a different URL, so it can't be added as a fixed-word
pass afterward) -- tsvtool strips escape sequences out of its input by
default, so `render_table` always passes it `--keep-escape-sequences`
(harmless for devices/diff, which have nothing pre-embedded to begin with).

### `diff --full`: what's installed but not configured

Plain `diff` only ever looks at apps *in the config* and reports
installed/missing for each. `--full` additionally lists every device app
that has no matching `pkg:` entry anywhere in the config, as a third status,
`extra` -- the same GMS/AOSP denylist `generate-config` uses keeps system
plumbing out of that list. This is a read against the device only (a single
`pm list packages -3`); it doesn't resolve app names via `aapt2`, so `extra`
rows show the package id in both the name and pkg columns.

### Install plan and confirmation

`apply` first checks, per device, which configured apps are actually
missing -- nothing is downloaded or installed yet at this point -- then
prints that plan (name/pkg/store of each pending app, plus a count of how
many are already installed) and asks for confirmation before doing anything,
per device. Already-installed apps are only ever summarized as a count here,
not logged individually; pass `-v`/`--verbose` to also see each one as it's
skipped during the actual install pass. Skip the prompt with
`-y`/`--yes`/`--noconfirm`/`--no-confirm`, or preview it without installing
anything via `--dry-run`. Declining for a device just skips installing on
that device -- `--enforce` (below) still runs afterward if requested.

### Uninstall confirmation

`uninstall` lists the apps and device(s) it's about to touch and asks for
confirmation, unless `--dry-run` or `-y`/`--yes`/`--noconfirm`/`--no-confirm`
is given.

### `apply --enforce`: removing what's not configured

`apply --enforce` runs the normal install, then -- per device -- finds the
same "extra" apps `diff --full` would report and offers to uninstall them,
prompting once for the whole batch (not once per app). Skip the prompt with
`-y`/`--yes`/`--noconfirm`/`--no-confirm`, or preview it without uninstalling
anything via `--dry-run`. Root modules get the same treatment: any
device-installed module with no matching `id:` anywhere in the config is
offered for removal too (its own separate prompt from the apps one), on
any device root actually resolves for -- see
[Root modules](#root-modules-apatchmagisk).

Set `enforce: true` at the top level of the config to make this the default
for that device/config, instead of having to pass `--enforce` every time:

```yaml
enforce: true
```

The CLI flag and the config key OR together -- either one is enough to turn
it on for a given run.

### `grant_permissions:` -- skip the runtime permission prompts

By default, `adb install` leaves every dangerous runtime permission
ungranted -- the app prompts for each one itself the first time it needs
it. Passing `-g` (`adb install -g`/`install-multiple -g`) grants all of
them upfront instead, at install time. `apply -g`/`--grant`/
`--grant-permissions`, or the equivalent config key, turns this on:

```yaml
grant_permissions: true
```

Same OR semantics as `enforce:` above -- the CLI flag and the config key
either one is enough. Only affects `gplay`/`github`/`url`/`local` installs
(all of them go through a real `adb install`/`install-multiple`
underneath); a no-op for `fdroid`/`izzyondroid`, since `fdroidcl install`
has no equivalent flag at all.

### Per-app `state:` -- not desired, or disabled

Each app entry can have a `state:` block:

```yaml
apps:
  - name: Facebook
    pkg: com.facebook.katana
    state:
      disabled: true

  - name: Bloatware I Don't Want Anymore
    pkg: com.example.bloat
    state:
      installed: false
```

- **`installed: false`** means this app isn't desired at all, even though its
  entry stays in the config. `apply` skips installing it (it won't show up
  in the normal install plan) and, if it's already present on the device,
  uninstalls it -- unconditionally, with its own plan+confirm step, no
  `--enforce` needed. This is different from `--enforce`'s "anything
  undeclared": here the app is still explicitly listed, just marked unwanted.
- **`disabled: true`** means the app should be installed (if missing) and
  then disabled via `pm disable-user` -- present but dormant, not "don't
  install". `apply` re-enables it (`pm enable`) if you flip this back to
  `false` or remove it. `pm disable-user` was chosen over `pm archive`:
  archiving frees the APK's storage, but un-archiving depends on the
  installer supporting an unarchive request, which isn't a safe assumption
  for anything other than `gplay` -- `disable-user` works uniformly
  regardless of store and is always reversible.

`diff` reflects both: an `installed: false` app shows as `unwanted` (present
but shouldn't be) or `removed` (correctly absent), and any app actually
disabled on the device (regardless of what `state.disabled` says) shows as
`disabled` instead of `installed`.

### `if:` -- per-device conditions on an apps:/modules: entry

Any `apps:` or `modules:` entry can have an `if:` block: a device that
doesn't match it behaves as if that entry weren't in the config at all, for
that device only -- not installed, not uninstalled, and (`--enforce`/
`--full`) counted as "extra"/unconfigured if it happens to be present
anyway. This is what lets one shared, imported file pick a different app
per device without a separate per-device override for each one:

```yaml
# imports/root.yaml, imported by both px5 (Pixel 5, codename redfin) and
# mp4 (Mi Pad 4, codename clover)
apps:
  - name: "APatch"
    pkg: me.bmax.apatch
    store: fdroid
    if:
      ro.product.device: redfin

  - name: "Magisk"
    pkg: com.topjohnwu.magisk
    store: github
    repo: topjohnwu/Magisk
    if:
      ro.product.device: clover
```

A `<condition>` is a map of `getprop` property name to its exact expected
value (as reported by `adb shell getprop`, e.g. `ro.product.device`,
`ro.build.characteristics`) -- or, via `type: config` (below), to a value
read from the config itself instead of a getprop; multiple keys AND
together. Two keys are special rather than condition names:

- **`not:`** negates its own nested `<condition>`.
- **`or:`** is true if *any* `<condition>` in its list is true.

Both can nest arbitrarily deep, and can sit alongside plain getprop keys in
the same map (still ANDed with them):

```yaml
if:
  ro.build.characteristics: tablet
  not:
    ro.product.manufacturer: acme
```

An expected value containing `*` is a glob rather than an exact match: `*`
stands for "zero or more of anything", every other character matches
itself literally (no `?`/`[...]`, just the one wildcard). This is for props
whose exact value legitimately varies but where only part of it (or just
its presence at all) is the actual signal:

```yaml
if:
  ro.lineage.build.version: "23.*"   # any 23.x LineageOS build, not 24.x
```

The bare sentinel `*` on its own matches *any* non-empty value, for when
even a version prefix isn't stable enough -- e.g. `ro.lineage.version`
embeds the build date and is unique per device, but
`ro.lineage.build.version` (the LineageOS major/minor branch, e.g. `23.2`)
is at least shared fleet-wide today. Pinning that exact string works until
the fleet upgrades to the next LineageOS release, at which point the
condition silently stops matching; `*` avoids that entirely:

```yaml
# imports/google.yaml -- disable LineageOS's own Etar in favor of Google
# Calendar, on any LineageOS device regardless of which release it's on.
apps:
  - name: "Calendar (Etar/LineageOS)"
    pkg: org.lineageos.etar
    state:
      installed: true
      disabled: true
    if:
      ro.lineage.build.version: "*"
```

A missing getprop (absent from the device's `getprop` dump entirely) never
matches any glob, including the bare `*`. An explicitly empty value only
fails to match the bare `*` sentinel specifically -- a real glob like
`23.*` simply can't match `""` on its own literal characters anyway, no
special-casing needed there. There's no way to match the literal string
`*` itself as a plain value -- no known getprop or config value is ever
actually that.

Evaluated per device, once per `apply`/`uninstall`/`diff`/`modules`
invocation -- every property is fetched in a single `adb shell getprop`
round trip (not one per property, not one per `if:`-gated entry) and reused
for every conditional entry in that run. A config with no `if:` anywhere
(every config that predates this feature) pays no cost for this at all: no
extra adb call, no rewritten copy, nothing.

#### `type: config` -- conditioning on the config itself, not a getprop

A bare `key: value` is shorthand for `key: {type: prop, value: value}` --
"compare against the device getprop named `key`", the only kind there was
before this. Writing the object form explicitly with `type: config`
instead reads `key` as a dotted path into the *resolved device config*
itself (`imports:`/meta-config scalar-cascade already applied -- the same
effective value everything else uses) rather than a getprop -- any key the
config has, arbitrarily nested: `root.framework`, `root.enabled`,
`adb.start_cmd`, `store`, whatever.

```yaml
# imports/root.yaml -- only makes sense alongside Magisk, not APatch
apps:
  - name: "WebUI X"
    pkg: com.dergoogler.mmrl.wx
    store: github
    repo: MMRLApp/WebUI-X-Portable
    asset: 'official\.apk$'
    if:
      root.framework:
        type: config
        value: magisk
```

This reads the literal YAML value -- it does not invoke `apply`/`modules`'
own `root.framework` auto-detection (probing the device directly when the
config doesn't pin one down; see `resolve_root_framework`), so pin
`root.framework:` explicitly in any device config a `type: config`
condition needs to see. An unrecognized `type:` (a typo, `type: cofnig`)
simply never matches -- `if:` blocks aren't schema-validated, the same
leniency an unrecognized/mistyped getprop name already gets.

## Shell completion

A zsh completion function is at
[`completions/_declaroid`](./completions/_declaroid) -- it completes
commands, flags, and `-d`/`--device` from currently connected adb devices
(serial + model/codename). The Nix package installs it to
`share/zsh/site-functions/_declaroid` automatically; if `declaroid` is on
your `$fpath` via that or your own `.zshrc`, completion just works.

## Development

The whole tool is the `declaroid` bash script at the repo root, plus a Nix
flake that packages it and its dependencies (`gplaydl` isn't in nixpkgs, so
it's vendored here at `pkgs/gplaydl`; `fdroidcl` and everything else are
pulled straight from nixpkgs).

```console
$ nix develop         # shellcheck, nixfmt, statix, actionlint, bats, + runtime deps
$ nix build .#declaroid
$ nix flake check     # bash -n + shellcheck + actionlint + the bats unit suite
$ statix check .
```

### Tests

- `tests/unit/` -- a [bats](https://github.com/bats-core/bats-core) suite
  covering the pure config/yq logic (`resolve_config`'s `imports:`
  handling, `app_rows`, `obtainium_rows`/`effective_obtainium_rows`,
  `list_extra_pkgs`) against fixture YAML, no device needed. Runs as part
  of `nix flake check`, or directly:

  ```console
  $ nix develop --command bats tests/unit
  ```

- `tests/e2e/` -- a bats suite that runs the real built binary against a
  real device or emulator: installs an app, `--enforce`-removes an
  unconfigured one, seeds an Obtainium repo, then uninstalls. CI runs this
  against a disposable emulator (see
  [`.github/workflows/e2e.yml`](./.github/workflows/e2e.yml)). To run it
  locally against a real connected device -- **this genuinely
  installs/uninstalls apps and enforces the test config, so only point it
  at a device you don't mind being modified**:

  ```console
  $ nix build .#declaroid -o result
  $ DECLAROID_BIN=./result/bin/declaroid nix develop --command bats tests/e2e
  ```

Keep this README in sync with the script's actual behavior -- see
[AGENTS.md](./AGENTS.md).

## License

GPL-3.0-or-later. See [LICENSE](./LICENSE).
