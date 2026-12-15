# Root modules and Xposed

## Root modules (APatch/Magisk)

`declaroid modules` shows which configured root modules -- [APatch](https://github.com/bmax121/APatch)
APModules or [Magisk](https://github.com/topjohnwu/Magisk) modules, same
on-disk format for either -- are actually installed/enabled on the device,
read-only:

```console
$ declaroid modules
INF Target device: Pixel_5 (redfin) at 192.0.2.10:42539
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
  A configured module that still carries the marker (the config changed
  before the reboot) gets it deleted by `apply`, so it stays.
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

On a rooted device with the F-Droid client installed, `apply` also adds a
module of its own, `declaroid_fdroid_privileged`, that makes F-Droid a
privileged system app; see [F-Droid auto-updates](fdroid.md#privileged-system-app-rooted).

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
  framework: apatch|magisk|kernelsu  # optional; skips auto-detection if you already know.
                             # --root-framework overrides both of these, for a
                             # single invocation (also works with generate-config
                             # and apply).
  grants:               # optional; apps that get su (see "root.grants" below)
    - com.example.app
  superkey_file: ~/.config/declaroid/apatch.key  # optional; APatch only, see below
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
INF Target device: MI_PAD_4 (clover) at 192.0.2.10:37819
OK Nothing to install on 192.0.2.10:37819 (30 already installed)
Module install plan for 192.0.2.10:37819: 1 module(s) to install
  Play Integrity Fix [INJECT] (playintegrityfix) [github]
Install these 1 module(s) on 192.0.2.10:37819? [y/N/m] y
INF Installing module Play Integrity Fix [INJECT] (playintegrityfix) [github]
INF Using latest release for KOWX712/PlayIntegrityFix
INF Downloading PlayIntegrityFix_v4.7-1-inject-s.zip
OK Play Integrity Fix [INJECT] (playintegrityfix) installed
OK All modules processed successfully
WRN 1 module(s) changed -- reboot the device(s) for changes to take effect
```

## `root.grants:` -- su grants for apps

A rooted device only hands `su` to apps its root framework has granted.
`root.grants:` lists the package ids that must have it; `apply` grants it
to each installed one, after the apps themselves are installed (a package
that is not installed yet is reported and skipped; the next `apply` picks it
up):

```yaml
root:
  grants:
    - com.example.terminal
    - com.example.automation
```

Alternatively, set `rootGrant: true` on an app entry (or `rootGrant = true;`
in the Nix configuration). The app's package is combined with `root.grants`,
with duplicates removed. `rootGrant: false` does not override an explicit entry
in `root.grants`; with `--enforce`, an otherwise unlisted grant is revoked.
App import overrides and device conditions are resolved before collecting grants.

```nix
apps."com.example.terminal" = {
  name = "Terminal";
  rootGrant = true;
};
```

- Idempotent: an app that already has su (with its current uid, which
  declaroid looks up with `pm list packages -U` at apply time) is left alone.
- Grants that are not in the list are never touched, so apps granted by hand
  (or by the framework's manager) stay. With `apply --enforce` (or
  `enforce: true`) every other allowed grant is revoked instead, after a
  confirmation (`-y` skips it). Only then does an empty list mean "nobody".
- Lists in `imports:` files add up with the config's own list.
- `--dry-run` prints what would be granted or revoked.
- `declaroid modules` shows a second table of the configured apps against the
  device: `granted`, `missing` (not granted yet) or `uninstalled`; `--full`
  also lists the other grants as `extra`.

How each framework is applied:

| Framework | Where the grants live | Takes effect |
| --- | --- | --- |
| Magisk | `policies` table of its database, edited with `magisk --sqlite` | at once (the daemon reads the table on every su request); an existing row keeps its logging/notification settings |
| APatch | `/data/adb/ap/package_config` (CSV `pkg,exclude,allow,uid,to_uid,sctx`) | after a reboot, or at once with `root.superkey_file` (below). Other columns of an existing line (`exclude`, `sctx`) are kept; a revoked app's line stays with `allow=0`, which only a reboot applies |
| KernelSU | kernel allowlist, set through its manager-only API | at once, with KernelSU UAPI version 7 on arm64; other versions fail without changes |

KernelSU needs a Linux host, its standard manager package installed and ADB shell already
granted root. Declaroid runs its bundled arm64 helper as the manager UID and
verifies each change against the live allowlist. It requires the official
KernelSU UAPI version 7 and does not support renamed managers or other Android
architectures. The existing grant to the ADB shell must be included when using
`--enforce`, or Declaroid can lose its own root access.

### Applying APatch grants without a reboot (`root.superkey_file`)

apd loads `package_config` into the kernel at boot, and only a process that
knows the superkey can make it do so later. `root.superkey_file` is the path
of a file on the machine running declaroid (not on the phone; `~/` works)
that holds the APatch superkey:

```yaml
root:
  framework: apatch
  superkey_file: ~/.config/declaroid/apatch.key
  grants: [com.example.terminal]
```

With it, `apply` writes `package_config` as before, then starts apd's uid
listener once with the key (`apd -s KEY uid-listener`) and stops it again,
which loads the grants into the kernel, and checks that each app can run
`su`. A grant that is in `package_config` but not live (for example from an
earlier run without the key) is loaded the same way. If the key file is
missing or the check fails, `apply` falls back to the reboot reminder.
Revocations (`--enforce`) are not applied live; they still need a reboot.

The key is a secret. declaroid reads it from the file and sends it over
`adb`'s stdin into a `0600` file on the phone, which the root script removes
right after starting apd; it is never printed, logged or put on the host's
command line. apd accepts the key only as an argument (not on stdin or in
the environment), so for the few seconds the listener runs, it is in apd's
argument list on the phone, where only root can read it. Keep the key file
`0600`; with Nix, give `superkey_file` the path as a string, never a Nix
path, which would copy the key into the store.

## `xposed:` -- Xposed module state and scope (Vector/LSPosed)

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
