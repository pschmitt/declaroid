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

@test "list_extra_pkgs: keep: names and globs are never extra, and are listed as kept" {
  run list_extra_pkgs "$(fixture list_extra_pkgs/keep.yaml)" fake-device
  [ "$status" -eq 0 ]
  [ "$output" = "com.example.extra3" ]

  run list_extra_pkgs "$(fixture list_extra_pkgs/keep.yaml)" fake-device kept
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "com.example.extra" ]
  [ "${lines[1]}" = "com.example.extra2" ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "enforce_config: a kept package is not removed even when listed in --enforce-only" {
  run enforce_config "$(fixture list_extra_pkgs/keep.yaml)" fake-device "" 1
  [ "$status" -eq 0 ]
  [ "$(cat "$UNINSTALLED")" = "com.example.extra3" ]

  : > "$UNINSTALLED"
  run enforce_config "$(fixture list_extra_pkgs/keep.yaml)" fake-device "" 1 "com.example.extra,com.example.extra3"
  [ "$status" -eq 0 ]
  [ "$(cat "$UNINSTALLED")" = "com.example.extra3" ]
}

@test "diff_rows --full: kept apps are quiet kept rows, not extra" {
  # shellcheck disable=SC2034 # read by diff_rows via dynamic scope
  DEVICE_SERIAL=fake-device
  # shellcheck disable=SC2329
  app_rows() { :; }
  run diff_rows "$(fixture list_extra_pkgs/keep.yaml)" 1 1
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | awk -F'\t' '$4=="extra"{print $2}')" = "com.example.extra3" ]
  [ "$(printf '%s\n' "$output" | awk -F'\t' '$4=="kept"{print $2}' | sort | paste -sd,)" = "com.example.extra,com.example.extra2" ]
}

@test "parse_only_phases: kinds map to phases, update is the install pass" {
  local -A ONLY_PHASES=()
  parse_only_phases "install,remove"
  [ -n "${ONLY_PHASES[install]:-}" ]
  [ -n "${ONLY_PHASES[remove]:-}" ]
  [ -z "${ONLY_PHASES[modules]:-}" ]

  ONLY_PHASES=()
  parse_only_phases "update"
  [ -n "${ONLY_PHASES[install]:-}" ]
  [ -z "${ONLY_PHASES[update]:-}" ]

  ONLY_PHASES=()
  parse_only_phases "enforce,settings,modules,grants"
  [ "${#ONLY_PHASES[@]}" -eq 4 ]
}

@test "parse_only_phases: an unknown kind is rejected" {
  local -A ONLY_PHASES=()
  run parse_only_phases "install,reboot"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid --only part: reboot"* ]]
}

@test "phase_on: everything runs without --only, only the listed parts with it" {
  # shellcheck disable=SC2034 # read by phase_on via dynamic scope
  local only_given=""
  local -A ONLY_PHASES=()
  phase_on install
  phase_on modules

  # shellcheck disable=SC2034 # read by phase_on
  only_given=1
  ONLY_PHASES[remove]=1
  phase_on remove
  run phase_on install
  [ "$status" -eq 1 ]
  run phase_on modules
  [ "$status" -eq 1 ]
}

@test "filter_rows_to_packages: --packages narrows a plan, no list leaves it alone" {
  local -a rows=($'A\tcom.a\tgplay' $'B\tcom.b\tgplay' $'C\tcom.c\tfdroid')
  local -A ONLY_PACKAGES=()
  filter_rows_to_packages rows
  [ "${#rows[@]}" -eq 3 ]

  ONLY_PACKAGES[com.b]=1
  ONLY_PACKAGES[com.c]=1
  filter_rows_to_packages rows
  [ "${#rows[@]}" -eq 2 ]
  [[ "${rows[0]}" == $'B\tcom.b'* ]]
  [[ "${rows[1]}" == $'C\tcom.c'* ]]

  # shellcheck disable=SC2034 # read by filter_rows_to_packages
  ONLY_PACKAGES=([com.zzz]=1)
  filter_rows_to_packages rows
  [ "${#rows[@]}" -eq 0 ]
}

@test "cmd_apply: --only and --packages reject bad values before touching a device" {
  run cmd_apply --only install,bogus
  [ "$status" -eq 2 ]
  run cmd_apply --packages 'com.a;x'
  [ "$status" -eq 2 ]
  run cmd_apply --only
  [ "$status" -eq 2 ]
}

@test "enforce_config: JSON mode emits a step event per removed package" {
  local out="$BATS_TEST_TMPDIR/steps.jsonl"
  # shellcheck disable=SC2034 # read by emit_event
  JSON_EVENTS=1
  enforce_config "$(fixture list_extra_pkgs/config.yaml)" fake-device "" 1 "com.example.extra,com.example.extra2" 9>"$out" 2>/dev/null
  run jq -r 'select(.event == "step" and .phase == "enforce" and .package == "com.example.extra2") | .status' "$out"
  [ "${lines[0]}" = "running" ]
  [ "${lines[1]}" = "ok" ]
  run jq -r 'select(.event == "step") | .package' "$out"
  [ "${#lines[@]}" -eq 4 ]
}

@test "enforce_config: a failing uninstall ends in an error step event" {
  local out="$BATS_TEST_TMPDIR/steps.jsonl"
  # shellcheck disable=SC2034 # read by emit_event
  JSON_EVENTS=1
  local real_adb
  real_adb="$(declare -f adb)"
  eval "${real_adb/adb ()/real_adb ()}"
  # shellcheck disable=SC2329
  adb() { [[ "$3" == "uninstall" ]] && return 1; real_adb "$@"; }
  enforce_config "$(fixture list_extra_pkgs/config.yaml)" fake-device "" 1 "com.example.extra" 9>"$out" 2>/dev/null || true
  run jq -r 'select(.event == "step") | .status' "$out"
  [ "${lines[0]}" = "running" ]
  [ "${lines[1]}" = "error" ]
}

@test "for_each_app: --packages leaves the apps outside the subset without step events" {
  local out="$BATS_TEST_TMPDIR/steps.jsonl"
  # shellcheck disable=SC2034 # read by emit_event / for_each_app
  JSON_EVENTS=1
  # shellcheck disable=SC2034 # read by for_each_app
  local -A ONLY_PACKAGES=([com.example.pending]=1)
  # shellcheck disable=SC2329
  fake_app() { true; }
  for_each_app "$(fixture build_plans/mixed.yaml)" fake_app 9>"$out" 2>/dev/null
  run jq -r 'select(.event == "step") | .package' "$out"
  [ "${lines[0]}" = "com.example.pending" ]
  [ "${lines[1]}" = "com.example.pending" ]
  [ "${#lines[@]}" -eq 2 ]
}
