#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
  unset DECLAROID_GPLAY_BACKEND DECLAROID_GPLAY_CLI_SESSION
  GPLAY_BACKEND=""
  CALLS="$BATS_TEST_TMPDIR/calls"
  : > "$CALLS"

  # Stand-ins for the two downloaders (a function wins over a PATH binary).
  # shellcheck disable=SC2329
  gplaydl() {
    printf 'gplaydl %s\n' "$*" >> "$CALLS"
    case "$1" in
      info)
        printf '│ Version   │ 10.0 (1037890124) (85124331) │\n'
        ;;
      download)
        # download PKG -o DIR ...
        printf 'apk' > "$4/$2.apk"
        ;;
    esac
  }
  # shellcheck disable=SC2329
  gplay-cli() {
    printf 'gplay-cli HOME=%s %s\n' "$HOME" "$*" >> "$CALLS"
    case "$1" in
      info)
        printf '\033[32mLatest Version\033[0m: 10.0 (versionCode: 85124331)\n'
        ;;
      download)
        # download PKG [VC] -o DIR --no-bundle
        local out="" prev="" a
        for a in "$@"
        do
          [[ "$prev" == -o ]] && out="$a"
          prev="$a"
        done
        if [[ "${FAKE_SINGLE:-}" == 1 ]]
        then
          printf 'apk' > "$out/$2_10.0.apk"
        else
          mkdir -p "$out/$2_10.0"
          printf 'base' > "$out/$2_10.0/$2_85124331_base.apk"
          printf 'split' > "$out/$2_10.0/$2_85124331_config.en.apk"
        fi
        ;;
    esac
  }
}

@test "set_gplay_backend: defaults to gplaydl" {
  set_gplay_backend
  [ "$(gplay_backend)" = gplaydl ]
}

@test "set_gplay_backend: the config key, overridden by the environment" {
  printf 'gplay_backend: gplay-cli\n' > "$BATS_TEST_TMPDIR/c.yaml"
  set_gplay_backend "$BATS_TEST_TMPDIR/c.yaml"
  [ "$(gplay_backend)" = gplay-cli ]
  DECLAROID_GPLAY_BACKEND=gplaydl set_gplay_backend "$BATS_TEST_TMPDIR/c.yaml"
  [ "$(gplay_backend)" = gplaydl ]
}

@test "set_gplay_backend: rejects an unknown backend" {
  DECLAROID_GPLAY_BACKEND=nope run set_gplay_backend
  [ "$status" -eq 2 ]
  [[ "$output" == *"Invalid Google Play backend"* ]]
}

@test "resolve_config: gplay_backend cascades in from an import" {
  mkdir -p "$BATS_TEST_TMPDIR/cfg"
  printf 'gplay_backend: gplay-cli\napps: []\n' > "$BATS_TEST_TMPDIR/cfg/base.yaml"
  printf 'imports:\n  - base.yaml\napps: []\n' > "$BATS_TEST_TMPDIR/cfg/dev.yaml"
  resolved="$(resolve_config "$BATS_TEST_TMPDIR/cfg/dev.yaml")"
  [ "$(yq -r '.gplay_backend' "$resolved")" = gplay-cli ]
  rm -f "$resolved"
}

@test "gplay_current_version_code: gplaydl" {
  run gplay_current_version_code com.example.app
  [ "$status" -eq 0 ]
  [ "$output" = 85124331 ]
}

@test "gplay_current_version_code: gplay-cli, with colored output" {
  GPLAY_BACKEND=gplay-cli
  run gplay_current_version_code com.example.app
  [ "$status" -eq 0 ]
  [ "$output" = 85124331 ]
}

@test "gplay_current_version_code: fails after the retries" {
  GPLAY_BACKEND=gplay-cli
  # shellcheck disable=SC2034 # read by gplay_current_version_code
  GPLAY_LOCK_TRIES=2
  # shellcheck disable=SC2329
  gplay-cli() { return 1; }
  # shellcheck disable=SC2329
  sleep() { :; }
  run gplay_current_version_code com.example.app
  [ "$status" -eq 1 ]
}

@test "gplay_download: gplaydl gets the version code and architecture" {
  mkdir "$BATS_TEST_TMPDIR/out"
  gplay_download com.example.app "$BATS_TEST_TMPDIR/out" 7 arm64
  grep -qx "gplaydl download com.example.app -o $BATS_TEST_TMPDIR/out -a arm64 -v 7" "$CALLS"
}

@test "gplay_cli_download: split files end up flat in the directory, no .apks" {
  GPLAY_BACKEND=gplay-cli
  out="$BATS_TEST_TMPDIR/out"
  mkdir "$out"
  # an older version's file must not survive
  : > "$out/com.example.app_1_base.apk"
  gplay_download com.example.app "$out" 85124331 arm64
  [ "$(find "$out" -mindepth 1 | sort | xargs -n1 basename | tr '\n' ' ')" = "com.example.app_85124331_base.apk com.example.app_85124331_config.en.apk " ]
  grep -q 'download com.example.app 85124331 -o .* --no-bundle' "$CALLS"
  # latest: no version argument
  gplay_download com.example.app "$out"
  grep -q 'download com.example.app -o .* --no-bundle' "$CALLS"
}

@test "gplay_cli_download: a single APK becomes <pkg>.apk" {
  GPLAY_BACKEND=gplay-cli
  # shellcheck disable=SC2034 # read by the gplay-cli stand-in
  FAKE_SINGLE=1
  out="$BATS_TEST_TMPDIR/out"
  mkdir "$out"
  gplay_download com.example.app "$out"
  [ "$(find "$out" -mindepth 1 -printf '%f\n')" = com.example.app.apk ]
}

@test "gplay_cli_download: fails when gplay-cli fails or writes nothing" {
  # shellcheck disable=SC2034 # read by gplay_backend
  GPLAY_BACKEND=gplay-cli
  out="$BATS_TEST_TMPDIR/out"
  mkdir "$out"
  # shellcheck disable=SC2329
  gplay-cli() { return 1; }
  run gplay_download com.example.app "$out"
  [ "$status" -eq 1 ]
  # shellcheck disable=SC2329
  gplay-cli() { :; }
  run gplay_download com.example.app "$out"
  [ "$status" -eq 1 ]
  [[ "$output" == *"produced no APK files"* ]]
  [ -z "$(find "$out" -mindepth 1)" ]
}

@test "gplay_cli_run: anonymous without a session file keeps HOME" {
  gplay_cli_run info com.example.app > /dev/null
  grep -q "gplay-cli HOME=$HOME info" "$CALLS"
}

@test "gplay_cli_run: the session is copied into a private HOME, refreshed, and removed" {
  session="$BATS_TEST_TMPDIR/session.json"
  printf '{"email":"a@example.org","auth_token":"SECRET","is_custom":true,"created_at":1}\n' > "$session"
  # shellcheck disable=SC2329
  gplay-cli() {
    printf '%s\n' "$HOME" > "$BATS_TEST_TMPDIR/home"
    cp "$HOME/.config/gplay-cli/session.json" "$BATS_TEST_TMPDIR/seen.json"
    printf '%s\n' "$(stat -c %a "$HOME")" > "$BATS_TEST_TMPDIR/mode"
  }
  DECLAROID_GPLAY_CLI_SESSION="$session" run gplay_cli_run info com.example.app
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
  [ "$(cat "$BATS_TEST_TMPDIR/mode")" = 700 ]
  [ "$(jq -r .auth_token "$BATS_TEST_TMPDIR/seen.json")" = SECRET ]
  # not the 12h-old original timestamp
  [ "$(jq -r '.created_at > 1000000' "$BATS_TEST_TMPDIR/seen.json")" = true ]
  [ "$(jq -r .created_at "$session")" = 1 ]
  [ ! -e "$(cat "$BATS_TEST_TMPDIR/home")" ]
}

@test "gplay_cli_run: an unreadable or invalid session file is an error, never logged" {
  DECLAROID_GPLAY_CLI_SESSION="$BATS_TEST_TMPDIR/missing.json" run gplay_cli_run info x
  [ "$status" -eq 1 ]
  printf 'not json SECRET\n' > "$BATS_TEST_TMPDIR/bad.json"
  DECLAROID_GPLAY_CLI_SESSION="$BATS_TEST_TMPDIR/bad.json" run gplay_cli_run info x
  [ "$status" -eq 1 ]
  [[ "$output" != *SECRET* ]]
}
