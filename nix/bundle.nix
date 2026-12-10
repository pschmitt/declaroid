# Builds a directory of APKs from a declaroid lock file (`declaroid lock`):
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
  lockFile,
  name ? "declaroid-bundle",
}:
let
  lock = lib.importJSON lockFile;
in
assert lib.assertMsg (
  lock.version or null == 1
) "${toString lockFile}: unsupported declaroid lock version";
linkFarm name (
  lib.mapAttrsToList (pkg: app: {
    name = "${pkg}.apk";
    path = fetchurl {
      name = "${pkg}.apk";
      inherit (app) url sha256;
    };
  }) lock.apps
)
