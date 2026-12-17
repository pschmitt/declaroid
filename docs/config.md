# Configuration

## Android settings

`settings:` declares Android settings. `apply` compares and updates each value
for the current Android user, and checks it after writing. `--dry-run` reports
changes without writing. Use the shorthands for common settings:

```yaml
settings:
  clock: 24h # or 12h
  hostname: mydevice01
  battery_percentage: true
  charging_limit: 80 # or false
  slow_charging: true
```

`battery_percentage` enables the system's battery percentage display. It uses
the LineageOS settings provider when available, selecting the inside-icon
style; otherwise it uses Android's standard setting. Other Android versions
and manufacturers control the placement and may display it beside the icon.

`charging_limit` stops charging at that percentage, with whatever battery
protection the device has:

- LineageOS: charging control in its "Limit charging" mode, any percentage
  from 1 to 100 (LineageOS's own screen may offer less of that range).
- Asus: the Battery care charging limit, 80, 90 or 100.
- Pixel: charging optimization's "Limit to 80 %", so only 80.

`false` turns the limit off. A percentage the device does not offer fails
`apply`; a device with none of these warns and is skipped.

`slow_charging` turns Asus's "Steady charging" on or off; other devices warn
and skip it.

For other SettingsProvider values, use `raw:`:

```yaml
settings:
  clock: 24h
  raw:
    - namespace: global
      key: adb_allowed_connection_time
      value: "0" # never expire previously authorized ADB hosts
```

The original list form remains supported. Imports merge by the underlying
namespace and key, with the last entry winning, including across shorthand and
raw forms. Within one map, raw entries take precedence over shorthands.

Namespaces are `system`, `secure`, `global`, or `lineage` (LineageOS's own
`lineagesettings/system` provider, skipped with a warning on other ROMs). Values are scalar strings,
numbers or booleans. Some settings require elevated permissions; add
`root: true` to an entry to run it through `su` on a rooted device. A failed
write fails `apply`. Android versions and vendors may ignore a setting or
interpret it differently even when it can be read back. `hostname` sets
the Android device name and checks whether the network stack enables DHCP
hostnames; it warns if it cannot confirm support. Vendors can override the
hostname source, so this check does not prove what the DHCP server receives.
It does not change the ADB serial. Do not configure both `auto.hostname` and
`global.device_name`, which refer to the same setting. An authorization timeout of zero keeps authorized keys valid
indefinitely; it does not authorize new keys.

## Config resolution

In order:

1. `--config FILE`
2. `$DECLAROID_CONFIG`
3. `${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/apps.yaml`

## `imports:` -- sharing apps/modules across config files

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
`apps:`/`modules:`/`profiles:`/`obtainium:`/`settings:` entries are merged in first (in
listed order), then the file's own. `modules:`/`profiles:`/`obtainium:` are
pure concatenation -- listing the same module/profile/obtainium repo in both
a shared file and the device file gives you two rows, not one. `apps:`
entries are deduped by `pkg`, last occurrence wins
outright (replacing every earlier one, not just adding alongside it); `settings:`
deduplicates by namespace and key in the same way. This means a
device's own `apps:` entry for a `pkg` it also gets from an import (e.g. its
own `state: {installed: false}`) actually overrides the imported one,
instead of producing two contradictory rows for the same app. An import can
itself have its own `imports:` (resolved recursively), and a cycle is
detected and rejected rather than hanging.

`enforce:`/`grant_permissions:`/`store:`/`gplay_backend:`/`abi:` (default: gplay-cli when a
Google account is configured, else gplaydl; see
[Stores](stores.md#backends-gplaydl-and-gplay-cli)) cascade in differently -- as a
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

`fdroid:` (see [F-Droid auto-updates](fdroid.md)) is merged key by key
instead: imports first, in listed order, then the file's own, so a device
can override a single key of a shared `fdroid:`.

`root.grants:` is the one part of `root:` that merges: the lists of the
imports and of the file itself add up (see
[Root modules](root-modules.md#rootgrants----su-grants-for-apps)).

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

## `configs:` -- applying several device configs in one invocation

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

Every other CLI flag you pass (`-y`, `--enforce`, `-v`, ...) is forwarded to
every listed config unchanged -- `-c`/`--config` itself is the only one
that's per-leaf. `-d`/`--device` (or `$TARGET_DEVICE`) is the exception, see
below. A config with `configs:` must not also set
`apps:`/`device:` of its own -- it's purely a fan-out list, never merged
with anything, so mixing the two is rejected as a config error rather than
silently picking one. Paths are relative to the file that references them,
same as `imports:`; a listed config may itself be another meta-config
(resolved recursively), and a cycle is detected and rejected the same way
`imports:` cycles are.

**Explicit device.** `--device` overrides a leaf's own `device:`, so passing
it to every leaf would evaluate every device's config against the one phone.
Instead, when `-d`/`--device` or `$TARGET_DEVICE` is given, declaroid resolves
the connected device(s) once (same matching and `--bulk` rules as above) and
runs only the leaves whose own `device:` matches that device (case-insensitive
substring of its serial, USB path, product, model or codename), pinned to its
serial. Leaves without a `device:` are skipped with a warning, since there is
no telling whether they belong to it. If no leaf matches, the run fails with
`no config in <meta> targets device '<query>'`. With `--bulk` each matched
device gets only its own leaf. Without an explicit device every leaf runs
against its own `device:`, as before. The `=== Config: ... ===` banner shows
the leaves actually run.

One listed config failing (a device that's not connected, a download that
errors out, ...) does not stop the rest from running -- every leaf always
runs, and the command's own exit status reflects whether *any* of them
failed, mirroring how `--bulk` already keeps going across multiple matched
devices within a single config rather than aborting on the first one.

`apply`'s F-Droid/IzzyOnDroid/`fdroid_repo` index refresh happens at most once per
invocation, not once per leaf -- even if several leaves configure `store:
fdroid`/`store: izzyondroid` apps, only the first one triggers `fdroidcl
update`/the IzzyOnDroid equivalent; the rest reuse that same refresh.

A meta-config *is* allowed to set `enforce:`/`grant_permissions:`/
`store:`/`obtainium_auto_track:`/`gplay_backend:`/`abi:` itself -- the same six scalars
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

## Device matching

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
  start_cmd: "adbhub connect px5"
```

Useful for a wireless-adb device that isn't reliably already connected --
`start_cmd` can be anything (`adbhub connect DEV`, which puts a device on
this host's adb server wherever it is attached, a wrapper script, ...). No further
retries beyond the one: if it still doesn't resolve, this fails the same way
it would without a `start_cmd` configured at all.

The teardown mirror: set `adb.auto_stop: true` and `adb.stop_cmd` to run a
command once a command's real device work is done, e.g. to disconnect
wireless adb again afterward:

```yaml
adb:
  start_cmd: "adbhub connect px5"
  auto_stop: true
  stop_cmd: "adb disconnect <serial>"
```

Applies to `apply`, `uninstall`, `diff`, and `modules` -- whichever command
actually resolved a device via the config. `stop_cmd` is best-effort: a
failing one only logs, it never fails the command itself. `auto_stop`
defaults to `false`, so plain `start_cmd` without it never disconnects
anything on its own.

## Android user/profile targeting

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

## `abi:` -- the CPU architecture of the device

```yaml
abi: arm64-v8a            # or an ordered list: [arm64-v8a, armeabi-v7a]
apps:
  - name: Restoid
    pkg: io.github.hddq.restoid
    store: fdroid
  - name: Some x86 build
    pkg: org.example.x
    store: fdroid
    abi: x86_64           # optional per-app override
```

A top-level setting, one per device config (it cascades in from `imports:`
like `store:`, so a shared `base.yaml` can carry it). F-Droid-format repos
publish some apps as one build per ABI, and fdroidcl without a connected
device takes the newest build whatever its native code, so a `lock` on an
x86 host used to pin the x86 build of an app meant for an arm64 phone.
declaroid now reads the repo index itself and picks the build the way
fdroidcl does for a device (the newest at or below the repo's suggested
version code that runs on one of the ABIs, else the newest that does):

- `lock` and `download` use the app's `abi:`, else the config's. An app with
  per-ABI builds and no `abi:` is an error, not a guess; apps without native
  code need none. `download` without `--abi ABI[,ABI...]` uses the ABIs of
  the one connected device (`ro.product.cpu.abilist`) if there is one.
- `apply` with an `abi:` installs the APK picked for it (through `adb
  install`); without one it leaves the choice to fdroidcl, which asks the
  device.
- Google Play downloads use gplaydl's architecture for the first ABI
  (`arm64-v8a` is `arm64`, `armeabi-v7a` is `armv7`, `x86`/`x86_64` is
  `x86`), recorded in the lock entry's `arch`; the default stays `arm64`.
  gplay-cli has no architecture option.
- In the Home Manager module a device takes `abi = "arm64-v8a";`.

## `grant_permissions:` -- skip the runtime permission prompts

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

## `keep:` -- apps that stay but are not managed

```yaml
keep:
  - de.example.bank        # a package id
  - dev.me.*.debug         # or a glob
```

A device often carries an app on purpose that the config should not manage
(no install, no update): list it under `keep:`. It is never "extra", so
`apply --enforce`, `--enforce-only` and `diff --full` leave it alone, and
`diff --full` shows it as a quiet `kept` row. An app that is also in `apps:`
is managed as usual. `keep:` lists of `imports:` and the config itself are
merged.

## Per-app `state:` -- not desired, or disabled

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
  A system app cannot be uninstalled without root: its data and updates are
  removed and it is disabled instead, which `diff` shows as `removed`.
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

## `if:` -- per-device conditions on an apps:/modules: entry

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

### `type: config` -- conditioning on the config itself, not a getprop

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

## Apps for Nix bundles

`declaroid lock` pins an app to a lock file next to the config (see
[Nix bundles](nix-bundles.md)). Which app entries it can pin depends on the
store: `gplay`, `github`, `url`, `fdroid` and `izzyondroid` always; `local`
only with a `path` that is a single APK file, which is how an app that is
only distributed as a manual download (APKMirror) goes into a bundle:

```yaml
- name: Hyperion Dock
  pkg: projekt.hyperion.dock
  store: local
  path: ~/Downloads/hyperion-dock.apk   # one file; "~" is expanded by lock/fetch
  sha256: 88fb0aee...11a5bcf3           # optional: lock fails if the file differs
```

`lock` records the file's hash and adds it to the Nix store; the bundle then
has a `requireFile` for it, satisfied on any machine by `declaroid fetch`
(from the store, a binary cache or `path` if the file is there). `apply`
installs it from the bundle like every other app. (`apk` in the Home Manager
module is for an APK that Nix builds or fetches itself; this is for a file
that only exists on your machine.)
