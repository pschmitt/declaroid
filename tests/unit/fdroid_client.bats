#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
}

write_config() {
  local f="$BATS_TEST_TMPDIR/config.yaml"
  printf '%s\n' "$1" > "$f"
  printf '%s\n' "$f"
}

@test "fdroid_client: defaults to the official client" {
  run fdroid_client "$(write_config 'apps: []')"
  [ "$status" -eq 0 ]
  [ "$output" = "org.fdroid.fdroid" ]
}

@test "fdroid_client: takes fdroid.client" {
  run fdroid_client "$(write_config $'fdroid:\n  client: org.fdroid.basic')"
  [ "$status" -eq 0 ]
  [ "$output" = "org.fdroid.basic" ]
}

@test "fdroid_client: refuses something that is not a package id" {
  run fdroid_client "$(write_config $'fdroid:\n  client: "x\'; reboot"')"
  [ "$status" -eq 1 ]
}

@test "fdroid_installer_client: nothing with fdroid.installer: false" {
  run fdroid_installer_client "$(write_config $'fdroid:\n  installer: false')"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "fdroid_privileged_mode: auto by default, true/false verbatim" {
  run fdroid_privileged_mode "$(write_config 'apps: []')"
  [ "$output" = auto ]
  run fdroid_privileged_mode "$(write_config $'fdroid:\n  privileged: false')"
  [ "$output" = false ]
  run fdroid_privileged_mode "$(write_config $'fdroid:\n  privileged: true')"
  [ "$output" = true ]
}

@test "fdroid_settings_rows: types follow the YAML values" {
  run fdroid_settings_rows "$(write_config $'fdroid:\n  settings:\n    appAutoUpdates: Always\n    expert: true\n    updateIntervalSeekBarPosition: 2')"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "appAutoUpdates${ROW_SEP}string${ROW_SEP}Always" ]
  [ "${lines[1]}" = "expert${ROW_SEP}boolean${ROW_SEP}true" ]
  [ "${lines[2]}" = "updateIntervalSeekBarPosition${ROW_SEP}int${ROW_SEP}2" ]
}

@test "prefs_xml_apply: replaces existing entries, keeping their type, and adds new ones" {
  local xml rows
  xml=$'<?xml version=\'1.0\' encoding=\'utf-8\' standalone=\'yes\' ?>\n<map>\n    <boolean name="expert" value="false" />\n    <string name="appAutoUpdates">OnlyWifi</string>\n    <long name="keepCacheFor" value="86400000" />\n</map>'
  rows="appAutoUpdates${ROW_SEP}string${ROW_SEP}Always"$'\n'"keepCacheFor${ROW_SEP}int${ROW_SEP}1"$'\n'"useTor${ROW_SEP}boolean${ROW_SEP}true"
  run bash -c 'source "$1"; printf "%s\n" "$2" | DECLAROID_PREF_ROWS="$3" prefs_xml_apply' _ "$BATS_TEST_DIRNAME/../../declaroid" "$xml" "$rows"
  [ "$status" -eq 0 ]
  [ "${lines[2]}" = '    <boolean name="expert" value="false" />' ]
  [ "${lines[3]}" = '    <string name="appAutoUpdates">Always</string>' ]
  [ "${lines[4]}" = '    <long name="keepCacheFor" value="1" />' ]
  [ "${lines[5]}" = '    <boolean name="useTor" value="true" />' ]
  [ "${lines[6]}" = '</map>' ]
}

@test "prefs_xml_apply: an empty <map /> gets the new keys" {
  run bash -c 'source "$1"; printf "%s\n" "<map />" | DECLAROID_PREF_ROWS="$2" prefs_xml_apply' _ "$BATS_TEST_DIRNAME/../../declaroid" "name${ROW_SEP}string${ROW_SEP}a<b&\"c\""
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = '<map>' ]
  [ "${lines[1]}" = '    <string name="name">a&lt;b&amp;&quot;c&quot;</string>' ]
  [ "${lines[2]}" = '</map>' ]
}

@test "prefs_xml_apply: a multi-line string value is replaced whole" {
  local xml=$'<map>\n    <string name="motd">line one\nline two</string>\n</map>'
  run bash -c 'source "$1"; printf "%s\n" "$2" | DECLAROID_PREF_ROWS="$3" prefs_xml_apply' _ "$BATS_TEST_DIRNAME/../../declaroid" "$xml" "motd${ROW_SEP}string${ROW_SEP}hi"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[1]}" = '    <string name="motd">hi</string>' ]
}

@test "fdroid_client_repo_rows: third-party repos once each, F-Droid's own left out" {
  local cfg
  cfg="$(write_config 'apps:
  - pkg: a
    store: fdroid
  - pkg: b
    store: izzyondroid
  - pkg: c
    store: izzyondroid
  - pkg: d
    store: fdroid
    fdroid_repo:
      url: https://app.example.org/fdroid/repo/
      fingerprint: "AB:CD:EF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC"
  - pkg: e
    store: gplay')"
  run fdroid_client_repo_rows "$cfg"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  printf '%s\n' "${lines[@]}" | grep -qx "https://apt.izzysoft.de/fdroid/repo${ROW_SEP}$IZZYONDROID_REPO_FPR"
  printf '%s\n' "${lines[@]}" | grep -qx "https://app.example.org/fdroid/repo${ROW_SEP}abcdef00112233445566778899aabbccddeeff00112233445566778899aabbcc"
}

@test "fdroid_repo_link: fdroidrepos scheme with the fingerprint" {
  run fdroid_repo_link "https://apt.izzysoft.de/fdroid/repo" "abc"
  [ "$output" = "fdroidrepos://apt.izzysoft.de/fdroid/repo?fingerprint=abc" ]
  run fdroid_repo_link "https://example.org/repo" ""
  [ "$output" = "fdroidrepos://example.org/repo" ]
}

@test "is_fdroid_format_store" {
  is_fdroid_format_store fdroid
  is_fdroid_format_store izzyondroid
  run is_fdroid_format_store gplay
  [ "$status" -eq 1 ]
}
