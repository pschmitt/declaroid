# Obtainium

## `obtainium:` -- tracking repos in the Obtainium app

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

### `obtainium_auto_track:` -- tracking every `store: github` app automatically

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
