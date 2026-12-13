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
  expected='_:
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
  [ "${lines[0]}" = '{ lib, ... }:' ]
  [ "${lines[2]}" = '  store = lib.mkDefault "gplay";' ]
  [ "${lines[3]}" = '  enforce = lib.mkDefault true;' ]
  [ "${lines[5]}" = '    clock = "24h";' ]
}

@test "to-nix: a meta config is refused" {
  printf 'configs:\n  - a.yaml\n' > "$BATS_TEST_TMPDIR/all.yaml"
  run cmd_to_nix "$BATS_TEST_TMPDIR/all.yaml"
  [ "$status" -ne 0 ]
}

@test "to-nix: comments stay next to their values" {
  cat > "$BATS_TEST_TMPDIR/frag.yaml" <<'YAML'
# Shared apps.

# Defaults.
enforce: true # remove the rest
apps:
  # Maps, of course.
  - name: Maps
    pkg: com.google.android.apps.maps
imports:
  # - imports/old.yaml
  - imports/new.yaml
YAML
  run cmd_to_nix --fragment "$BATS_TEST_TMPDIR/frag.yaml"
  [ "$status" -eq 0 ]
  # yq takes the comments above the first key as the document's.
  expected='# Shared apps.
#
# Defaults.
{ lib, ... }:
{
  enforce = lib.mkDefault true; # remove the rest
  apps = {
    # Maps, of course.
    "com.google.android.apps.maps" = {
      name = "Maps";
    };
  };
  imports = [
    # - imports/old.yaml
    ./imports/new.nix
  ];
}'
  [ "$output" = "$expected" ]
}
