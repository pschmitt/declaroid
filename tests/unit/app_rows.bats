#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
  CONFIG="$(fixture app_rows/basic.yaml)"
}

@test "app_rows: an app with no overrides picks up the top-level defaults" {
  run app_rows "$CONFIG"
  [ "$status" -eq 0 ]

  local row
  row="$(printf '%s\n' "${lines[@]}" | grep "^A${ROW_SEP}com.example.a${ROW_SEP}")"
  [ "$row" = "A${ROW_SEP}com.example.a${ROW_SEP}fdroid${ROW_SEP}${ROW_SEP}"'\.apk$'"${ROW_SEP}${ROW_SEP}0${ROW_SEP}${ROW_SEP}${ROW_SEP}true${ROW_SEP}false${ROW_SEP}${ROW_SEP}${ROW_SEP}" ]
}

@test "app_rows: an app's own store/repo/profile override the defaults" {
  run app_rows "$CONFIG"
  [ "$status" -eq 0 ]

  local row
  row="$(printf '%s\n' "${lines[@]}" | grep "^B${ROW_SEP}com.example.b${ROW_SEP}")"
  [ "$row" = "B${ROW_SEP}com.example.b${ROW_SEP}github${ROW_SEP}example/b${ROW_SEP}"'\.apk$'"${ROW_SEP}${ROW_SEP}all${ROW_SEP}${ROW_SEP}${ROW_SEP}true${ROW_SEP}false${ROW_SEP}${ROW_SEP}${ROW_SEP}" ]
}

@test "app_rows: state.installed: false is reported, not coalesced away" {
  run app_rows "$CONFIG"
  [ "$status" -eq 0 ]

  local row
  row="$(printf '%s\n' "${lines[@]}" | grep "^C${ROW_SEP}com.example.c${ROW_SEP}")"
  [[ "$row" == *"${ROW_SEP}false${ROW_SEP}false${ROW_SEP}${ROW_SEP}${ROW_SEP}" ]]
}

@test "app_rows: state.disabled: true is reported" {
  run app_rows "$CONFIG"
  [ "$status" -eq 0 ]

  local row
  row="$(printf '%s\n' "${lines[@]}" | grep "^D${ROW_SEP}com.example.d${ROW_SEP}")"
  [[ "$row" == *"${ROW_SEP}true${ROW_SEP}true${ROW_SEP}${ROW_SEP}${ROW_SEP}" ]]
}

@test "app_rows: fdroid_repo as a map or a plain URL, a map without url is flagged" {
  run app_rows "$(fixture app_rows/fdroid_repo.yaml)"
  [ "$status" -eq 0 ]

  [[ "${lines[0]}" == *"${ROW_SEP}https://example.org/repo${ROW_SEP}AB:CD${ROW_SEP}" ]]
  [[ "${lines[1]}" == *"${ROW_SEP}https://example.net/repo${ROW_SEP}${ROW_SEP}" ]]
  [[ "${lines[2]}" == *"${ROW_SEP}!invalid${ROW_SEP}AB${ROW_SEP}" ]]
  [[ "${lines[3]}" == *"${ROW_SEP}true${ROW_SEP}false${ROW_SEP}${ROW_SEP}${ROW_SEP}" ]]
}

@test "app_rows: an app's abi (string or list) is the last field" {
  local cfg="$BATS_TEST_TMPDIR/abi.yaml"
  printf 'apps:\n  - {name: S, pkg: a.s, abi: arm64-v8a}\n  - {name: L, pkg: a.l, abi: [arm64-v8a, armeabi-v7a]}\n  - {name: N, pkg: a.n}\n' > "$cfg"
  run app_rows "$cfg"
  [[ "${lines[0]}" == *"${ROW_SEP}arm64-v8a" ]]
  [[ "${lines[1]}" == *"${ROW_SEP}arm64-v8a,armeabi-v7a" ]]
  [[ "${lines[2]}" == *"${ROW_SEP}false${ROW_SEP}${ROW_SEP}${ROW_SEP}" ]]
}
