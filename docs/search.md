# Search, add and download

## `search`: finding a package id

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

`--fdroid-repo URL` (with `--fdroid-fingerprint SHA256` to pin its index)
searches one other F-Droid-format repo instead of F-Droid's own; it implies
`--store fdroid`, and `add` writes the entry with a `fdroid_repo`. See
[the fdroid_repo option](stores.md#fdroid-with-fdroid_repo-any-other-f-droid-format-repo).

`--store` picks `gplay`, `fdroid`, `izzyondroid`, or `any` (default). `any`
means gplay + fdroid -- `izzyondroid` is a separate, explicit opt-in (see
[the izzyondroid store](stores.md#izzyondroid) for why), not folded into `any`.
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

## `add`: search, then append to the config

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

## `download`/`dl`/`fetch`: search, then save the APK(s)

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
