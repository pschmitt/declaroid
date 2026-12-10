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
in
assert
  lib.attrNames bundle.playApps == [
    "com.example.cli"
    "com.example.play"
  ];
pkgs.runCommand "declaroid-bundle-requirefile" { nativeBuildInputs = [ pkgs.nix ]; } ''
  export NIX_STATE_DIR=$TMPDIR/state NIX_LOG_DIR=$TMPDIR/log HOME=$TMPDIR
  ${checks}
  touch "$out"
''
