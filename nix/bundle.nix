# Builds a directory of APKs from declaroid lock files (`declaroid lock`):
# one fixed-output fetchurl per app, linked as <pkg>.apk; a Google Play app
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
  # The recursive fixed-output path of a Play app. It has no builder: if it
  # is neither in the store nor substitutable, building fails with `message`.
  # Backend and architecture only matter for fetching it (declaroid reads
  # them from the lock entry): the hash covers the result.
  fetchGplay =
    pkg: app:
    let
      name = "${pkg}-${toString app.versionCode}";
    in
    (requireFile {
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
    }).overrideAttrs
      (old: {
        # requireFile marks its result unfree, which would make evaluating
        # a bundle fail for everyone without allowUnfree; the app's own
        # license is not what this path (a pinned file) is about.
        meta = removeAttrs old.meta [ "license" ];
      });
  # An app given as an APK is not also asked for from Play.
  apps = lib.filterAttrs (pkg: _: !(apks ? ${pkg})) (
    lib.foldl' (acc: file: acc // readLock file) { } (lib.filter (f: f != null) lockFiles)
  );
  # The Play apps' paths by package id (the bundle's own dependencies; for
  # the flake check that they are where `declaroid fetch` puts them).
  playApps = lib.mapAttrs fetchGplay (lib.filterAttrs (_: app: (app.store or null) == "gplay") apps);
in
(linkFarm name (
  lib.mapAttrsToList
    (name: path: {
      inherit name path;
    })
    (
      lib.mapAttrs' (
        pkg: app:
        if (app.store or null) == "gplay" then
          lib.nameValuePair pkg playApps.${pkg}
        else
          lib.nameValuePair "${pkg}.apk" (fetchurl {
            name = "${pkg}.apk";
            inherit (app) url sha256;
          })
      ) apps
      // lib.mapAttrs' (pkg: path: lib.nameValuePair "${pkg}.apk" path) apks
    )
)).overrideAttrs
  (old: {
    passthru = (old.passthru or { }) // {
      inherit playApps;
    };
  })
