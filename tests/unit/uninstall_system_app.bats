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

  # An updated system app: adb uninstall "succeeds", the app stays
  # shellcheck disable=SC2329
  adb() {
    shift 2
    case "$*" in
      uninstall*) return 0 ;;
      *"pm list packages"*) printf 'package:com.example.system\n' ;;
    esac
  }
}

@test "uninstall_app: fails for a system app and points to state.disabled" {
  run uninstall_app

  [ "$status" -eq 1 ]
  [[ "$output" == *"use state.disabled: true"* ]]
}
