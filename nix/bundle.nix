# Builds a directory of APKs from declaroid lock files (`declaroid lock`):
# one fixed-output fetchurl per app, linked as <pkg>.apk (`declaroid lock`
# and `fetch` also add the same file to the store, so a URL that has changed
# since is no problem once it is cached); an app from a local file (`store:
# local` with a `path`) is a flat `requireFile` of that name, to be added by
# `declaroid lock`/`fetch` on a machine that has the file; a Google Play app
# is a recursive fixed-output path named <pkg>-<versionCode> that Nix cannot
# fetch (Play needs a session, and anonymous downloads are throttled):
# `requireFile` asks for it to be added to the store first, outside Nix, with
# `declaroid fetch <lock file>`, and is satisfied by it or by a binary cache.
# The path is the one `nix-store --add-fixed --recursive sha256` makes of the
# directory of base + split APKs, which is what `declaroid lock` and `fetch`
# add, so existing lock files keep working. It is linked as the directory
# <pkg>/. The same app in several bundles is the same store path. Install
# from the bundle with `declaroid apply --bundle <result>`.
{
  lib,
  fetchurl,
  linkFarm,
  requireFile,
}:
{
  # One lock file, or several (one per device config) merged into one
  # bundle; for an app in more than one, the last lock file wins.
  lockFile ? null,
  lockFiles ? [ lockFile ],
  # Extra APKs by package id ({ "org.example.app" = <derivation or path>; }),
  # e.g. built by Nix; they win over a lock file's entry for the same app.
  apks ? { },
  name ? "declaroid-bundle",
}:
let
  readLock =
    file:
    let
      lock = lib.importJSON file;
    in
    assert lib.assertMsg (
      lock.version or null == 1
    ) "${toString file}: unsupported declaroid lock version";
    lock.apps;
  # requireFile marks its result unfree, which would make evaluating a
  # bundle fail for everyone without allowUnfree; the license of the app is
  # not what such a pinned path is about.
  noLicense =
    drv:
    drv.overrideAttrs (old: {
      meta = removeAttrs old.meta [ "license" ];
    });
  # The flat fixed-output path of an app from a local file: what
  # `nix-store --add-fixed sha256 <file named <pkg>.apk>` makes, the same
  # path a fetchurl of that name and hash has.
  requireLocal =
    pkg: app:
    noLicense (requireFile {
      name = "${pkg}.apk";
      inherit (app) hash;
      message = ''
        The APK of ${pkg} is not in the Nix store. It is a local file
        (${app.path or "see the app's path: in the declaroid config"}), pinned with the hash ${app.hash}.

        Add it with

          declaroid fetch <the lock file>

        on a machine that has the file (or any binary cache that has it
        provides it), or by hand: name the file ${pkg}.apk and run

          nix-store --add-fixed sha256 ${pkg}.apk
      '';
    });
  # The recursive fixed-output path of a Play app. It has no builder: if it
  # is neither in the store nor substitutable, building fails with `message`.
  # Backend and architecture only matter for fetching it (declaroid reads
  # them from the lock entry): the hash covers the result.
  fetchGplay =
    pkg: app:
    let
      name = "${pkg}-${toString app.versionCode}";
    in
    noLicense (requireFile {
      inherit name;
      inherit (app) hash;
      hashMode = "recursive";
      message = ''
        The Google Play app ${pkg} (versionCode ${toString app.versionCode}) is not in the Nix store.

        Google Play apps are fetched outside Nix. Add it with

          declaroid fetch <the lock file>

        (`declaroid lock` adds what it downloads, too), or by hand: put the
        base and split APKs of exactly that version into a directory named
        ${name} and run

          nix-store --add-fixed --recursive sha256 ${name}

        The result must have the hash ${app.hash}.
      '';
    });
  # An app given as an APK is not also asked for from Play.
  apps = lib.filterAttrs (pkg: _: !(apks ? ${pkg})) (
    lib.foldl' (acc: file: acc // readLock file) { } (lib.filter (f: f != null) lockFiles)
  );
  # The Play apps' paths by package id (the bundle's own dependencies; for
  # the flake check that they are where `declaroid fetch` puts them).
  playApps = lib.mapAttrs fetchGplay (lib.filterAttrs (_: app: (app.store or null) == "gplay") apps);
  # Everything but Play apps, by file name: fetchurl or requireFile.
  apkApps = lib.mapAttrs' (
    pkg: app:
    lib.nameValuePair "${pkg}.apk" (
      if (app.store or null) == "local" then
        requireLocal pkg app
      else
        fetchurl {
          name = "${pkg}.apk";
          inherit (app) url sha256;
        }
    )
  ) (lib.filterAttrs (_: app: (app.store or null) != "gplay") apps);
in
(linkFarm name (
  lib.mapAttrsToList (name: path: { inherit name path; }) (
    playApps // apkApps // lib.mapAttrs' (pkg: path: lib.nameValuePair "${pkg}.apk" path) apks
  )
)).overrideAttrs
  (old: {
    passthru = (old.passthru or { }) // {
      inherit playApps apkApps;
      # Each package's own output, by package id: `link` is its name in the
      # bundle directory, `drv` the store path. `declaroid apply` builds just
      # the packages a run installs (`<bundle>.byPackage."<pkg>".drv`) instead
      # of the whole bundle, which holds the APKs of every device.
      byPackage =
        lib.mapAttrs (pkg: drv: {
          link = pkg;
          inherit drv;
        }) playApps
        // lib.mapAttrs' (
          file: drv:
          lib.nameValuePair (lib.removeSuffix ".apk" file) {
            link = file;
            inherit drv;
          }
        ) (apkApps // lib.mapAttrs' (pkg: path: lib.nameValuePair "${pkg}.apk" path) apks);
    };
  })
