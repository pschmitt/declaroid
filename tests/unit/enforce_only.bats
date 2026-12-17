#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
  UNINSTALLED="$BATS_TEST_TMPDIR/uninstalled"
  : > "$UNINSTALLED"

  # shellcheck disable=SC2329
  adb() {
    if [[ "$3" == "shell" && "$*" == *"pm list packages -3"* ]]
    then
      printf 'package:com.example.a\npackage:com.example.tracked\npackage:com.example.extra\npackage:com.example.extra2\npackage:com.example.extra3\n'
      return 0
    fi
    if [[ "$3" == "uninstall" ]]
    then
      printf '%s\n' "$4" >> "$UNINSTALLED"
      return 0
    fi
    echo "fake adb: unhandled invocation: $*" >&2
    return 1
  }
}

@test "parse_enforce_only: accepts package ids, rejects anything else" {
  run parse_enforce_only "com.example.a,org.foo.bar_baz"
  [ "$status" -eq 0 ]

  run parse_enforce_only "com.example.a,;rm -rf"
  [ "$status" -eq 1 ]

  run parse_enforce_only "nodots"
  [ "$status" -eq 1 ]

  run parse_enforce_only ""
  [ "$status" -eq 1 ]
}

@test "filter_enforce_only: keeps only listed packages, in input order" {
  run filter_enforce_only "com.b,com.d" com.a com.b com.c com.d
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "com.b" ]
  [ "${lines[1]}" = "com.d" ]
}

@test "enforce_config: without a list removes every extra (unchanged behaviour)" {
  run enforce_config "$(fixture list_extra_pkgs/config.yaml)" fake-device "" 1
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$UNINSTALLED")" -eq 3 ]
}

@test "enforce_config: an --enforce-only list removes only those extras" {
  run enforce_config "$(fixture list_extra_pkgs/config.yaml)" fake-device "" 1 "com.example.extra2"
  [ "$status" -eq 0 ]
  [ "$(cat "$UNINSTALLED")" = "com.example.extra2" ]
}

@test "enforce_config: a configured or tracked package in the list is never removed" {
  run enforce_config "$(fixture list_extra_pkgs/config.yaml)" fake-device "" 1 "com.example.a,com.example.tracked,com.example.extra"
  [ "$status" -eq 0 ]
  [ "$(cat "$UNINSTALLED")" = "com.example.extra" ]
  [[ "$output" == *"com.example.a is not an unconfigured app"* ]]
}

@test "enforce_config: an --enforce-only package that is not on the device is ignored" {
  run enforce_config "$(fixture list_extra_pkgs/config.yaml)" fake-device "" 1 "com.example.gone"
  [ "$status" -eq 0 ]
  [ ! -s "$UNINSTALLED" ]
}

@test "enforce_config: --dry-run with --enforce-only uninstalls nothing" {
  run enforce_config "$(fixture list_extra_pkgs/config.yaml)" fake-device 1 1 "com.example.extra"
  [ "$status" -eq 0 ]
  [ ! -s "$UNINSTALLED" ]
  [[ "$output" == *"would uninstall 1 app(s)"* ]]
}

@test "diff --full's extra rows are exactly list_extra_pkgs (what enforce removes)" {
  # shellcheck disable=SC2034 # read by diff_rows via dynamic scope
  DEVICE_SERIAL=fake-device
  # shellcheck disable=SC2329
  app_rows() { :; }
  local cfg
  cfg="$(fixture list_extra_pkgs/config.yaml)"
  expected="$(list_extra_pkgs "$cfg" fake-device | sort)"
  actual="$(diff_rows "$cfg" 1 1 | awk -F'\t' '$4=="extra"{print $2}' | sort)"
  [ -n "$expected" ]
  [ "$expected" = "$actual" ]
}

@test "cmd_apply: --no-enforce cannot be combined with --enforce or --enforce-only" {
  run cmd_apply --no-enforce --enforce
  [ "$status" -eq 2 ]
  [[ "$output" == *"--no-enforce cannot be combined"* ]]

  run cmd_apply --no-enforce --enforce-only com.example.a
  [ "$status" -eq 2 ]
}

@test "cmd_apply: --enforce-only rejects a malformed package list" {
  run cmd_apply --enforce-only 'com.example.a;reboot'
  [ "$status" -eq 2 ]
  [[ "$output" == *"Invalid package id"* ]]
}
