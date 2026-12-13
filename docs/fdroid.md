# F-Droid auto-updates

declaroid installs `fdroid`/`izzyondroid`/`fdroid_repo` apps over adb. On
its own that leaves them with no installer of record, and the F-Droid
client then only *offers* updates. `apply` sets things up so the client
keeps them updated without asking:

| What | Rooted | Not rooted |
|---|---|---|
| F-Droid becomes the installer of record of every F-Droid-format app, and of itself | yes | yes |
| F-Droid becomes a privileged system app (silent installs, not only updates) | yes, by default | -- |
| `fdroid.settings` written into F-Droid's preferences | yes | -- |
| Repos of `izzyondroid`/`fdroid_repo` apps offered to F-Droid | yes (checked every run) | yes (asked once) |

None of it needs configuration. The `fdroid:` section only changes the
defaults:

```yaml
fdroid:
  client: org.fdroid.fdroid   # the F-Droid client package (default)
  installer: true             # false: leave installer attribution alone
  privileged: auto            # auto (default) | true | false, see below
  repos: true                 # false: never ask F-Droid to add repos
  settings:                   # F-Droid's own preference keys, verbatim
    appAutoUpdates: Always    # OnlyWifi (F-Droid's default) | Always | Never
```

`fdroid:` is merged key by key across [`imports:`](config.md), so a shared
import can set it and a device can override one key.

## Installer of record

Android 12+ lets an app store update an app without a prompt only when it
installed that app. F-Droid 2.x does this on its own whenever it is the
installer of record and the app targets a recent enough SDK.

- A new install of an F-Droid-format app goes through `adb install -i
  org.fdroid.fdroid` as soon as the client is on the device. declaroid
  then downloads the APK itself for the device's ABIs instead of using
  `fdroidcl install`, which can't set an installer.
- An app that is already installed with no installer (`installer=null`
  or the adb shell) is reinstalled in place: the same APK is pulled from
  the device and installed again with `-r -i org.fdroid.fdroid`. Same
  version, same signature, and the app's data is kept. This includes the F-Droid
  client itself, which can then update itself without a prompt.
- An app another store installed (Play, Obtainium, ...) is left alone. Its
  APK is usually signed by someone else, so F-Droid could not update it
  anyway.

`pm set-installer` would be the obvious tool, but it is refused from the
adb shell ("Caller does not have same cert as new installer package") and,
on Android 16, even as root ("Unknown calling UID: 0").

## Privileged system app (rooted)

F-Droid 2.0 removed support for the old Privileged Extension. When F-Droid
holds `INSTALL_PACKAGES` itself, its installer needs no prompt, not even for a first
install. Only a privileged system app gets that permission.

With root (APatch or Magisk, see [Root modules](root-modules.md)) and the
client installed, `apply` adds a generated module,
`declaroid_fdroid_privileged`, to the device's `modules:`:

- `system/priv-app/<client>/` holds the newest f-droid.org build of the
  client that is **older** than the installed one, signed by the same key.
  The installed copy becomes its update and keeps its data, the way a
  ROM's preinstalled F-Droid gets updated. declaroid checks that the
  installed APK is byte for byte an f-droid.org build (its sha256 is in
  F-Droid's index). Otherwise it can't vouch for the signature and skips
  the module. It also skips the module when the installed build is the
  oldest one the index lists.
- `system/etc/permissions/privapp-permissions-<client>.xml` allows
  `INSTALL_PACKAGES` and explicitly denies every other platform permission
  the APK requests. Without an entry, a ROM that enforces privapp
  permissions would refuse to boot. The deny entries also keep F-Droid
  from getting privileges it only requests for ROM builds.

Like any module, it takes effect after a reboot (`--reboot`). Afterwards
`dumpsys package org.fdroid.fdroid` shows `SYSTEM`, `UPDATED_SYSTEM_APP`
and `PRIVILEGED`.

F-Droid requests `INSTALL_PACKAGES` from 2.1 on; 2.0.x does not, and
`apply` warns about that. The module can go in anyway: an updated system
app gets an allowlisted privileged permission as soon as a newer version
requests it.

`privileged: true` turns a skipped module into a warning or an error.
`privileged: false` removes a module an earlier run installed. An explicit
`modules:` entry with the id `declaroid_fdroid_privileged` takes precedence
over the generated one.

## Settings (rooted)

`fdroid.settings` keys are F-Droid's own SharedPreferences keys, used
verbatim and not translated into a declaroid vocabulary. Read them from
`/data/data/org.fdroid.fdroid/shared_prefs/org.fdroid.fdroid_preferences.xml`
on a rooted device. F-Droid 2.x's useful ones are `appAutoUpdates` and
`repoAutoUpdates` (`OnlyWifi`, `Always`, `Never`). 1.x's
`updateAutoDownload` is migrated by 2.0 and no longer read.

An existing key keeps its element type (an existing `long` stays a
`long`). A new key gets the YAML value's type: `boolean`, `int`, `float`,
or `string` for everything else. When something changes, `apply` stops
F-Droid first, so it can't write its in-memory copy back, then writes the
file. The settings need a client that has been opened once, so that the
file exists, and a device unlocked since boot.

## Repos

F-Droid only updates an app if it knows the repo the app comes from.
For every `izzyondroid` or `fdroid_repo` repo the config uses, `apply`
opens F-Droid's "add repository" screen with a
`fdroidrepos://<repo>?fingerprint=<sha256>` link, and you confirm with one
tap. Android has no way to add a repo silently. F-Droid only reads
`additional_repos.json` from a ROM when it creates its database, so a
module can't do it for an existing install either.

- Rooted: F-Droid's database shows which repos it already has, so the
  link only opens for a missing one, on every run until it's added.
- Not rooted: there is no way to tell, so each repo is asked for once per
  device. The record is under `${XDG_CACHE_HOME:-~/.cache}/declaroid/fdroid-repo-links/`;
  delete it to be asked again.
