#!/usr/bin/env bats

load helpers/load_declaroid

# A Nix bundle links each Play app as a symlink to its store directory.

setup() {
  load_declaroid
  mkdir -p "$BATS_TEST_TMPDIR/store/app-1"
  : > "$BATS_TEST_TMPDIR/store/app-1/base.apk"
  : > "$BATS_TEST_TMPDIR/store/app-1/config.en.apk"
  : > "$BATS_TEST_TMPDIR/store/app-1/main.1.obb"
  mkdir -p "$BATS_TEST_TMPDIR/bundle"
  ln -s "$BATS_TEST_TMPDIR/store/app-1" "$BATS_TEST_TMPDIR/bundle/com.example.app"
  # shellcheck disable=SC2329
  install_apk_files() { shift; printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/installed"; }
}

@test "install_splits finds the APKs of a symlinked app directory" {
  run install_splits "" "$BATS_TEST_TMPDIR/bundle/com.example.app"
  [ "$status" -eq 0 ]
  grep -q 'base.apk' "$BATS_TEST_TMPDIR/installed"
  grep -q 'config.en.apk' "$BATS_TEST_TMPDIR/installed"
  [[ "$output" == *main.1.obb* ]]
}

@test "install_splits fails for a directory without APKs" {
  mkdir "$BATS_TEST_TMPDIR/empty"
  run install_splits "" "$BATS_TEST_TMPDIR/empty"
  [ "$status" -eq 1 ]
}
