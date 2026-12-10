# Builds a directory of APKs from declaroid lock files (`declaroid lock`):
# one fixed-output fetchurl per app, linked as <pkg>.apk. The same app in
# several bundles is the same store path, so it is downloaded (or
# substituted from a binary cache) once. Install from it with
# `declaroid apply --bundle <result>`.
{
  lib,
  fetchurl,
  linkFarm,
}:
{
  # One lock file, or several (one per device config) merged into one
  # bundle; for an app in more than one, the last lock file wins.
  lockFile ? null,
  lockFiles ? [ lockFile ],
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
  apps = lib.foldl' (acc: file: acc // readLock file) { } (lib.filter (f: f != null) lockFiles);
in
linkFarm name (
  lib.mapAttrsToList (pkg: app: {
    name = "${pkg}.apk";
    path = fetchurl {
      name = "${pkg}.apk";
      inherit (app) url sha256;
    };
  }) apps
)
