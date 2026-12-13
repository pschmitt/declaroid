#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
}

@test "to-nix: apps and modules keyed, imports as .nix paths, quoting" {
  cat > "$BATS_TEST_TMPDIR/phone.yaml" <<'YAML'
device: redfin
imports:
  - imports/base.yaml
apps:
  - name: Old
    pkg: org.example.app
  - name: 'Say "hi" ${x}'
    pkg: org.example.app
    if:
      root.framework: {type: config, value: magisk}
modules:
  - id: zygisksu
    name: Zygisk Next
    asset: 'a\.zip$'
YAML
  run cmd_to_nix "$BATS_TEST_TMPDIR/phone.yaml"
  [ "$status" -eq 0 ]
  # shellcheck disable=SC2016 # Nix text, not shell
  expected='# Converted from phone.yaml by declaroid to-nix.
{ ... }:
{
  device = "redfin";
  imports = [
    ./imports/base.nix
  ];
  apps = {
    "org.example.app" = {
      name = "Say \"hi\" \${x}";
      "if" = {
        "root.framework" = {
          type = "config";
          value = "magisk";
        };
      };
    };
  };
  modules = {
    zygisksu = {
      name = "Zygisk Next";
      asset = "a\\.zip$";
    };
  };
}'
  [ "$output" = "$expected" ]
}

@test "to-nix --fragment: cascading scalars become lib.mkDefault" {
  printf 'store: gplay\nenforce: true\nsettings:\n  clock: 24h\n' > "$BATS_TEST_TMPDIR/base.yaml"
  run cmd_to_nix --fragment "$BATS_TEST_TMPDIR/base.yaml"
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = '{ lib, ... }:' ]
  [ "${lines[3]}" = '  store = lib.mkDefault "gplay";' ]
  [ "${lines[4]}" = '  enforce = lib.mkDefault true;' ]
  [ "${lines[6]}" = '    clock = "24h";' ]
}

@test "to-nix: a meta config is refused" {
  printf 'configs:\n  - a.yaml\n' > "$BATS_TEST_TMPDIR/all.yaml"
  run cmd_to_nix "$BATS_TEST_TMPDIR/all.yaml"
  [ "$status" -ne 0 ]
}
