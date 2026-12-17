#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
  # shellcheck disable=SC2034
  DEVICE_SERIAL="fake-device"
  # shellcheck disable=SC2034
  DRY_RUN=""
  CURRENT_NAME="Files"
  CURRENT_PKG="com.example.system"
  STATE="$BATS_TEST_TMPDIR/disabled"
  CALLS="$BATS_TEST_TMPDIR/calls"

  # A system app: adb uninstall fails, disable-user works
  # shellcheck disable=SC2329
  adb() {
    shift 2
    printf '%s\n' "$*" >> "$CALLS"
    case "$*" in
      uninstall*) return 1 ;;
      *"pm list packages -s -d"*) [[ ! -f "$STATE" ]] || printf 'package:com.example.system\n' ;;
      *"pm list packages"*) printf 'package:com.example.system\n' ;;
      *"pm disable-user"*) touch "$STATE" ;;
    esac
  }
}

@test "uninstall_app: clears and disables a system app" {
  run uninstall_app

  [ "$status" -eq 0 ]
  [[ "$output" == *"is a system app: disabled"* ]]
  grep -q "pm clear" "$CALLS"
}

@test "uninstall_app: leaves an already disabled system app alone" {
  touch "$STATE"

  run uninstall_app

  [ "$status" -eq 0 ]
  ! grep -q "^uninstall" "$CALLS"
}
