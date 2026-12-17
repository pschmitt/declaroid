# Commands

```console
$ declaroid COMMAND [OPTIONS]
```

## Command list

| Command | Description |
|---|---|
| `apply` | Download (if not already cached) and install configured apps and root modules (shows a plan, prompts to confirm) |
| `uninstall` | Uninstall configured apps (no download) |
| `diff` | Show which configured apps are installed vs missing, no changes made (`--full`: also list device apps not in the config) |
| `show PKG` | Show what the config and the lock file say about one package: store, repo/URL/asset, hashes, the locked version, whether `keep:` protects it and which file (the config or an import) its `apps:` entry comes from. Read-only; `--json` emits one `app_detail` event. With `-d`, `if:` conditions are evaluated for that device |
| `modules` | Show configured root modules (APatch/Magisk) and `root.grants` grants vs what's on the device, read-only (`--full`: also list device modules/grants not in the config; `apply` actually installs/grants them) |
| `search QUERY` | Search Google Play and/or F-Droid; no device or config needed |
| `add QUERY` | Search, then append the picked app to the config (fzf picker if more than one match) |
| `download QUERY`, `dl` | Search, then download the picked app's APK(s) to `-o`/`--output` (default: `.`); no device or config needed |
| `lock` | Pin the config's github/url/fdroid/izzyondroid apps to a URL and sha256, and gplay apps to a version code and NAR hash, and a single `local` APK file to its hash, in `CONFIG.lock.json` (or the config's `lock_file:`); every pinned APK is also added to the Nix store (see [Nix bundles](nix-bundles.md)); `-o FILE` writes elsewhere |
| `fetch [LOCKFILE...]` | Put every app of lock files (default: the config's lock file) into the Nix store for `lib.mkBundle`: substituted from a binary cache, else got outside Nix (a Play app at exactly the locked version code, a URL, or the local file) and hash-checked, then added; exits non-zero listing what it could not provide (see [Nix bundles](nix-bundles.md#fetch)). `fetch` used to be an alias of `download`; that is now `download`/`dl` only |
| `devices`, `list` | List connected adb devices (serial, model, codename, connection) |
| `clear-cache [PKG...]` | Remove cached APK downloads, all of them or just the given package(s) |
| `generate-config`, `dump` | Print a YAML config seeded from what's installed on a device |
| `to-nix [--fragment] [FILE]` | Print a YAML config (FILE or `-c`), comments included, as a Nix module for `lib.declaroidConfiguration`; `--fragment` for a shared file that others import (see [Device configs in Nix](nix-configurations.md#converting-yaml)) |

## Options

| Flag | Applies to | Description |
|---|---|---|
| `-c, --config FILE` | all | Path to the apps YAML config |
| `-d, --device QUERY` | all | Target device (see [device matching](config.md#device-matching)) |
| `-k, --dry-run, --dryrun` | all | Print what would happen instead of doing it (apply/uninstall/clear-cache: what would be installed/removed; `add`: the YAML entry instead of writing it; `download`: what would be downloaded; `generate-config` with `-o`: print instead of writing the file). No-op on commands that are already read-only (`devices`/`diff`/`modules`/`search`) |
| `-f, --force-download` | apply, download | Re-download even if a cached copy exists (gplay only for `download` -- fdroid/izzyondroid cache on fdroidcl's own terms) |
| `-b, --bundle DIR` | apply | Install apps that have a `DIR/<pkg>.apk` from there instead of their store, e.g. a bundle built by `lib.mkBundle` (default: `$DECLAROID_BUNDLE`) |
| `--enforce` | apply | Also uninstall device apps that aren't in the config (prompts once per device); same as config `enforce: true` |
| `-g, --grant, --grant-permissions` | apply | Pass `-g` to `adb install`/`install-multiple`, granting every runtime permission at install time instead of prompting later (gplay/github/url/local, and fdroid/izzyondroid when declaroid installs the APK itself -- with an `abi:` or the F-Droid client on the device -- not through `fdroidcl install`); same as config `grant_permissions: true` |
| `--reboot` | apply | Reboot the target device(s) at the end if any module(s) were installed (no-op otherwise) |
| `--only KIND,...` | apply | Run just these parts of apply: `install`, `update` (the same pass as `install`), `remove` (apps the config marks for removal), `enforce` (the unconfigured apps: all, or those of `--enforce-only`), `settings`, `modules`, `grants`. `--remove-only` is `--only remove`. Without `--only` everything runs; with it, the config's `enforce: true` is ignored |
| `--packages PKG,...` | apply | Restrict install, remove and enforce to these packages (a subset of the plan); `keep:` is still respected |
| `--no-enforce` | apply | Ignore the config's `enforce: true` for this run: nothing unconfigured is removed. Not combinable with `--enforce`/`--enforce-only` |
| `--enforce-only PKG,...` | apply | Like `--enforce`, but apps only and only the listed packages (comma-separated, repeatable), and only if they are still "extra" (exactly `diff --full`'s extra rows); modules and su grants are left alone. For callers that previewed the extras and must not remove anything else |
| `-y, --yes, --noconfirm, --no-confirm` | apply, apply --enforce, uninstall, clear-cache | Skip the confirmation prompt. Apply's app/module install/uninstall/`--enforce` prompts also accept `m`/manual (`[y/N/m]`), which opens an fzf multi-select to narrow the batch down to specific apps/modules instead of all-or-nothing (requires `fzf`) |
| `-v, --verbose` | apply | Also log each already-installed app as it's skipped, instead of just a count in the plan |
| `-o, --output FILE\|DIR` | generate-config, download | generate-config: write to FILE instead of stdout; download: DIR to save the APK(s) in (default: `.`) |
| `--system` | generate-config | Include system apps too (default: third-party only) |
| `--no-labels, --fast` | generate-config | Skip app name resolution, use the package id instead |
| `-j, --jobs N` | generate-config | Resolve up to N app names in parallel (default: 6) |
| `--full` | diff, modules | Also list device apps/modules that aren't in the config, as `extra` |
| `--json` | apply, diff, modules | Emit JSON Lines events on stdout instead of a table/log lines, see [JSON output](#json-output). Without a terminal, `FORCE_COLOR=1` or `CLICOLOR_FORCE=1` keeps the colors of the human output; `NO_COLOR` turns them off |
| `--root-framework apatch\|magisk\|kernelsu` | apply, modules, generate-config | Force which root framework to use instead of the config's `root.framework`/auto-detection |
| `--abi ABI[,ABI...]` | download | CPU ABIs to pick an F-Droid build for (default: the connected device's; `apply`/`lock` use the config's `abi:`) |
| `--fdroid-repo URL` | search, add, download | Search another F-Droid-format repo (implies `--store fdroid`); `add` writes it as the app's `fdroid_repo` |
| `--fdroid-fingerprint SHA256` | search, add, download | Signing certificate fingerprint to pin the `--fdroid-repo` index to |
| `--store gplay\|fdroid\|izzyondroid\|any` | search, add, download | Which store(s) to search (default: `any`; `izzyondroid` is opt-in, not part of `any`) |
| `-l, --limit N` | search, add, download | Max results per store (default: 10) |
| `--sort-by KEY` | diff, devices | Sort output case-insensitively. diff: `name` (default) or `pkg`. devices: `serial` (default), `model`, `codename`, or `connection` |
| `--bulk, --all-devices, --all` | all | Target every matching device instead of erroring out on ambiguity |
| `--push` | fetch, lock | Push every path of the lock to the binary cache with `niks3 push --stdin` (lock: every APK it adds to the store; warns if `niks3` is not on the PATH) |
| `--no-push` | fetch, lock | Do not push, even with `DECLAROID_PUSH=1` (`programs.declaroid.push.enable`), which makes `--push` the default; `DECLAROID_PUSH_PIN_PREFIX` (`push.pinPrefix`) also pins every pushed path as `PREFIX<name>` with `niks3 pins create`, so the cache's GC keeps it |
| `-h, --help` | all | Show help |

`apply` fetches only what its install pass needs, and only when it installs
something: the bundle's APKs of the packages to install, and the index of each
F-Droid-format repo an unbundled app comes from. Runs without an install pass
(`--only remove`, `enforce`, `modules`, `grants`) or with nothing to install
touch neither. An index that cannot be updated is a warning when an earlier
copy is cached (the install uses it); without one only the apps that need that
repo fail.

## Generating a config from an existing device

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

Each app also gets a `profile:` (see [Android user/profile targeting](config.md#android-userprofile-targeting))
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

## Table output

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

## JSON output

`apply`, `diff`, `modules` and `show` take `--json` for consumers such as a web UI.
stdout then carries only JSON Lines: one object per line, flushed as soon as
each fact is known. Log lines become `log` events; output of external tools
(adb, the store clients) goes to stderr. Every object has an `event` field:

| Event | Fields |
|---|---|
| `start` | `command`, `device`, plus `full` (diff, modules), `framework` (modules), `enforce` and `dry_run` (apply) |
| `app` (diff) | `package`, `label`, `source` (store), `status` (`installed`, `missing`, `disabled`, `unwanted`, `removed`, `extra`, `kept`: protected by `keep:`), `action` (`install`, `remove`, `keep`, `extra`, `kept`), `installed`, `current` (the device's versionCode or `null`), `wanted` (always `null`: a read-only diff doesn't resolve the store's latest version) |
| `module` (modules) | `name`, `id`, `version`, `enabled` (true, false, null), `state` (`installed`, `missing`, `extra`) |
| `grant` (modules) | `package`, `uid` (or `null`), `state` (`granted`, `missing`, `uninstalled`, `extra`) |
| `step` (apply) | `phase` (`install`, `uninstall`, `enforce`), `package`, `label`, `source`, `status` (`running`, then `ok` or `error`), `message` |
| `app_detail` (show) | `package`, `configured`, `config` (the entry's `name`, `store`, `repo`, `asset`, `path`, `url`, `sha256`, `profile`, `abi`, `fdroid_repo`, `state`, or `null`), `lock` (the lock file's entry or `null`), `lock_file` (`""` when none), `keep`, `origin` (file of the winning `apps:` entry, or `null`) |
| `log` | `level` (`info`, `warn`, `error`), `message` |
| `summary` | diff: `configured`, `installed`, `missing`, `disabled`, `unwanted`, `removed`, `extra`, `kept`; modules: `installed`, `missing`, `extra`, `grants_granted`, `grants_missing` |
| `error` | `code`, `message`, plus per code: `no_config_for_device` (a meta config has no leaf whose `device:` matches the device; `device`, `query`, `config`). A fixable condition, not a crash: no `done` follows the failed device |
| `done` | `ok` (apply also `exit_code`) |

`diff` covers apps only (no settings), `app` events arrive unsorted, in the
order the device is queried. A device without root gets a `start` and an
empty `summary` from `modules`. With several devices or `configs:`, every
device gets its own `start` ... `summary`; `done` closes each run. Pass `--yes`
to `apply` (there is no prompt to answer on a pipe).

```console
$ declaroid diff --json -d redfin | jq -c 'select(.event == "app" and .action == "install")'
```

## `diff --full`: what's installed but not configured

Plain `diff` only ever looks at apps *in the config* and reports
installed/missing for each. `--full` additionally lists every device app
that has no matching `pkg:` entry anywhere in the config, as a third status,
`extra` -- the same GMS/AOSP denylist `generate-config` uses keeps system
plumbing out of that list. This is a read against the device only (a single
`pm list packages -3`); it doesn't resolve app names via `aapt2`, so `extra`
rows show the package id in both the name and pkg columns.

## Install plan and confirmation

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

## Uninstall confirmation

`uninstall` lists the apps and device(s) it's about to touch and asks for
confirmation, unless `--dry-run` or `-y`/`--yes`/`--noconfirm`/`--no-confirm`
is given.

## `apply --enforce`: removing what's not configured

`apply --enforce` runs the normal install, then -- per device -- finds the
same "extra" apps `diff --full` would report and offers to uninstall them,
prompting once for the whole batch (not once per app). Skip the prompt with
`-y`/`--yes`/`--noconfirm`/`--no-confirm`, or preview it without uninstalling
anything via `--dry-run`. Root modules get the same treatment: any
device-installed module with no matching `id:` anywhere in the config is
offered for removal too (its own separate prompt from the apps one), on
any device root actually resolves for -- see
[Root modules](root-modules.md#root-modules-apatchmagisk).

Set `enforce: true` at the top level of the config to make this the default
for that device/config, instead of having to pass `--enforce` every time:

```yaml
enforce: true
```

The CLI flag and the config key OR together -- either one is enough to turn
it on for a given run.

`--enforce-only PKG,PKG` is the narrow form: it removes just the listed
packages, and only those that are still "extra" (the same selection as
`diff --full`, so a configured, tracked or system package is never removed
even if listed), skips module and su-grant enforcement, and overrides
`enforce: true`. A tool that showed the user the extras can pass back exactly
what was confirmed.
