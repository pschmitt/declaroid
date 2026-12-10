# Builds a directory of APKs from declaroid lock files (`declaroid lock`):
# one fixed-output fetchurl per app, linked as <pkg>.apk; a Google Play app
# is a fixed-output derivation running gplaydl at its pinned version code,
# linked as the directory <pkg>/ (base + split APKs). The same app in
# several bundles is the same store path, so it is downloaded (or
# substituted from a binary cache) once. Install from it with
# `declaroid apply --bundle <result>`.
{
  lib,
  fetchurl,
  linkFarm,
  stdenvNoCC,
  cacert,
  # The gplaydl that downloads Play apps (the flake passes its own).
  gplaydl,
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
  # A fixed-output derivation: gplaydl needs the network, the NAR hash of
  # the directory it fills pins the result. Once built and cached, Play no
  # longer has to serve that version code.
  fetchGplay =
    pkg: app:
    stdenvNoCC.mkDerivation {
      name = "${pkg}-${toString app.versionCode}";
      nativeBuildInputs = [
        gplaydl
        cacert
      ];
      outputHashMode = "recursive";
      outputHashAlgo = null;
      outputHash = app.hash;
      SSL_CERT_FILE = "${cacert}/etc/ssl/certs/ca-bundle.crt";
      dontUnpack = true;
      dontFixup = true;
      buildPhase = ''
        runHook preBuild
        export HOME="$TMPDIR"
        mkdir "$out"
        gplaydl download ${lib.escapeShellArg pkg} -o "$out" -a ${
          lib.escapeShellArg (app.arch or "arm64")
        } -v ${toString app.versionCode}
        runHook postBuild
      '';
      installPhase = "true";
    };
  apps = lib.foldl' (acc: file: acc // readLock file) { } (lib.filter (f: f != null) lockFiles);
in
linkFarm name (
  lib.mapAttrsToList
    (name: path: {
      inherit name path;
    })
    (
      lib.mapAttrs' (
        pkg: app:
        if (app.store or null) == "gplay" then
          lib.nameValuePair pkg (fetchGplay pkg app)
        else
          lib.nameValuePair "${pkg}.apk" (fetchurl {
            name = "${pkg}.apk";
            inherit (app) url sha256;
          })
      ) apps
      // lib.mapAttrs' (pkg: path: lib.nameValuePair "${pkg}.apk" path) apks
    )
)
