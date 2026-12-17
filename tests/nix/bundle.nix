# The Google Play apps of a bundle are requireFile paths (nothing downloads
# in the sandbox). Their output paths must be the ones `declaroid lock` and
# `declaroid fetch` make with `nix-store --add-fixed --recursive sha256` of
# a directory named <pkg>-<versionCode>, which `nix-store --print-fixed-path`
# computes: so existing lock files keep working.
{ self, pkgs }:
let
  inherit (pkgs) lib;
  lock = lib.importJSON ./fixtures/play.lock.json;
  bundle = self.lib.mkBundle pkgs { lockFile = ./fixtures/play.lock.json; };
  checks = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (pkg: drv: ''
      expected=$(nix-store --print-fixed-path --recursive sha256 ${
        builtins.convertHash {
          hash = lock.apps.${pkg}.hash;
          toHashFormat = "base16";
        }
      } ${pkg}-${toString lock.apps.${pkg}.versionCode})
      [ "$expected" = ${builtins.unsafeDiscardStringContext drv.outPath} ] || {
        echo "${pkg}: requireFile is ${builtins.unsafeDiscardStringContext drv.outPath}, add-fixed makes $expected" >&2
        exit 1
      }
      echo "${pkg}: $expected"
    '') bundle.playApps
  );
  # The flat ones: a fetchurl (hex sha256) or, for a local file, a
  # requireFile; both are what `nix-store --add-fixed sha256 <file named
  # <pkg>.apk>` makes.
  flatChecks = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (
      file: drv:
      let
        app = lock.apps.${lib.removeSuffix ".apk" file};
        hex =
          app.sha256 or (builtins.convertHash {
            inherit (app) hash;
            toHashFormat = "base16";
          });
      in
      ''
        expected=$(nix-store --print-fixed-path sha256 ${hex} ${file})
        [ "$expected" = ${builtins.unsafeDiscardStringContext drv.outPath} ] || {
          echo "${file}: the bundle has ${builtins.unsafeDiscardStringContext drv.outPath}, add-fixed makes $expected" >&2
          exit 1
        }
        echo "${file}: $expected"
      ''
    ) bundle.apkApps
  );
in
assert
  lib.attrNames bundle.apkApps == [
    "org.example.file.apk"
    "org.example.gh.apk"
  ];
assert
  lib.attrNames bundle.playApps == [
    "com.example.cli"
    "com.example.play"
  ];
# Every package has its own output (what `apply` builds instead of the whole
# bundle): the link name it has in the bundle directory, and its path.
assert
  lib.attrNames bundle.byPackage == [
    "com.example.cli"
    "com.example.play"
    "org.example.file"
    "org.example.gh"
  ];
assert bundle.byPackage."com.example.play".link == "com.example.play";
assert bundle.byPackage."org.example.gh".link == "org.example.gh.apk";
assert bundle.byPackage."org.example.gh".drv == bundle.apkApps."org.example.gh.apk";
pkgs.runCommand "declaroid-bundle-requirefile" { nativeBuildInputs = [ pkgs.nix ]; } ''
  export NIX_STATE_DIR=$TMPDIR/state NIX_LOG_DIR=$TMPDIR/log HOME=$TMPDIR
  ${checks}
  ${flatChecks}
  touch "$out"
''
