#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
  config="$BATS_TEST_TMPDIR/settings.yaml"
  cat > "$config" <<'YAML'
settings:
  - namespace: system
    key: time_12_24
    value: "24"
YAML
}

@test "settings are compared and written with the selected user" {
  # Called indirectly by sync_settings.
  # shellcheck disable=SC2329
  adb() {
    case "$*" in
      *' get '*) printf '12\n' ;;
      *' put '*) printf '%s\n' "$*" >> "$BATS_TEST_TMPDIR/calls" ;;
    esac
  }
  # The mock deliberately keeps the old value: readback must detect failure.
  run sync_settings "$config" device 10 ""
  [ "$status" -ne 0 ]
  grep -q "settings --user '10' put 'system' 'time_12_24' '24'" "$BATS_TEST_TMPDIR/calls"
}

@test "dry run does not write settings" {
  # Called indirectly by sync_settings.
  # shellcheck disable=SC2329
  adb() {
    case "$*" in
      *' get '*) printf '12\n' ;;
      *) return 1 ;;
    esac
  }
  run sync_settings "$config" device 0 1
  [ "$status" -eq 0 ]
  [[ "$output" == *'Would update Android setting system.time_12_24'* ]]
}

@test "invalid namespaces are rejected without adb" {
  sed -i 's/namespace: system/namespace: bad/' "$config"
  # Called indirectly if validation fails to reject the entry.
  # shellcheck disable=SC2329
  adb() { return 99; }
  run sync_settings "$config" device 0 ""
  [ "$status" -ne 0 ]
}

@test "imports merge settings by namespace and key with last value winning" {
  cat > "$BATS_TEST_TMPDIR/base.yaml" <<'YAML'
settings:
  - namespace: system
    key: time_12_24
    value: "12"
  - namespace: global
    key: adb_allowed_connection_time
    value: "0"
YAML
  cat > "$config" <<'YAML'
imports:
  - base.yaml
settings:
  - namespace: system
    key: time_12_24
    value: "24"
YAML
  resolved="$(resolve_config "$config")"
  [ "$(yq '.settings | length' "$resolved")" -eq 2 ]
  [ "$(yq -r '.settings[] | select(.key == "time_12_24") | .value' "$resolved")" = 24 ]
  rm -f "$resolved"
}

@test "auto hostname resolves to the device name and warns when DHCP support is unknown" {
  cat > "$config" <<'YAML'
settings:
  - namespace: auto
    key: hostname
    value: test-phone
YAML
  # Called indirectly by sync_settings.
  # shellcheck disable=SC2329
  adb() {
    case "$*" in
      *'cmd overlay lookup'*) return 1 ;;
      *' get '*) printf 'old-name\n' ;;
      *) return 1 ;;
    esac
  }
  run sync_settings "$config" device 0 1
  [ "$status" -eq 0 ]
  [[ "$output" == *'Cannot confirm DHCP hostname support'* ]]
  [[ "$output" == *'Would update Android setting global.device_name'* ]]
}

@test "shorthand normalizes clock and hostname alongside raw entries" {
  cat > "$config" <<'YAML'
settings:
  clock: 24h
  hostname: mydevice01
  raw:
    - namespace: global
      key: adb_allowed_connection_time
      value: 0
YAML
  run normalize_settings "$config"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.[0].value' <<< "$output")" = 24 ]
  [ "$(jq -r '.[1].key' <<< "$output")" = hostname ]
  [ "$(jq -r '.[2].key' <<< "$output")" = adb_allowed_connection_time ]
}

@test "shorthand overrides raw imported clock and inherits hostname" {
  cat > "$BATS_TEST_TMPDIR/base.yaml" <<'YAML'
settings:
  - namespace: system
    key: time_12_24
    value: "12"
  - namespace: auto
    key: hostname
    value: shared-phone
YAML
  cat > "$config" <<'YAML'
imports:
  - base.yaml
settings:
  clock: 24h
YAML
  resolved="$(resolve_config "$config")"
  [ "$(yq '.settings | length' "$resolved")" -eq 2 ]
  [ "$(yq -r '.settings[] | select(.key == "time_12_24") | .value' "$resolved")" = 24 ]
  [ "$(yq -r '.settings[] | select(.key == "hostname") | .value' "$resolved")" = shared-phone ]
  rm -f "$resolved"
}

@test "invalid shorthand is rejected before contacting the device" {
  printf 'settings:\n  clock: 25h\n' > "$config"
  # Called indirectly if validation fails.
  # shellcheck disable=SC2329
  adb() { return 99; }
  run sync_settings "$config" device 0 ""
  [ "$status" -ne 0 ]
}

@test "battery percentage shorthand accepts booleans only" {
  printf 'settings:\n  battery_percentage: true\n' > "$config"
  run normalize_settings "$config"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.[0] | [.namespace, .key, .value] | join(" ")' <<< "$output")" = 'auto battery_percentage 1' ]
  printf 'settings:\n  battery_percentage: false\n' > "$config"
  run normalize_settings "$config"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.[0].value' <<< "$output")" = 0 ]
  printf 'settings:\n  battery_percentage: inside\n' > "$config"
  run normalize_settings "$config"
  [ "$status" -ne 0 ]
}

@test "battery shorthand uses Lineage provider when available" {
  printf 'settings:\n  battery_percentage: true\n' > "$config"
  # Called indirectly by sync_settings.
  # shellcheck disable=SC2329
  adb() {
    case "$*" in
      *'content query'*) printf 'Row: 0 _id=1, name=status_bar_show_battery_percent, value=0\n' ;;
      *) return 1 ;;
    esac
  }
  run sync_settings "$config" device 0 1
  [ "$status" -eq 0 ]
  [[ "$output" == *'Would update LineageOS setting status_bar_show_battery_percent'* ]]
}

@test "battery shorthand falls back when Lineage provider is absent" {
  printf 'settings:\n  battery_percentage: true\n' > "$config"
  # Called indirectly by sync_settings.
  # shellcheck disable=SC2329
  adb() {
    case "$*" in
      *'content query'*) printf 'Error: Could not find provider: lineagesettings\n' ;;
      *'settings --user'*' get '*) printf '0\n' ;;
      *) return 1 ;;
    esac
  }
  run sync_settings "$config" device 0 1
  [ "$status" -eq 0 ]
  [[ "$output" == *'Would update Android setting system.status_bar_show_battery_percent'* ]]
}

@test "battery shorthand rejects unexpected provider failures" {
  printf 'settings:\n  battery_percentage: true\n' > "$config"
  # Called indirectly by sync_settings.
  # shellcheck disable=SC2329
  adb() { printf 'Permission denied\n'; }
  run sync_settings "$config" device 0 ""
  [ "$status" -ne 0 ]
}

@test "charging limit shorthand sets LineageOS charging control" {
  printf 'settings:\n  charging_limit: 70\n' > "$config"
  run normalize_settings "$config"
  [ "$status" -eq 0 ]
  [ "$(jq -r 'map([.namespace, .key, .value] | join(" ")) | join(",")' <<< "$output")" = 'lineage charging_control_mode 3,lineage charging_control_charging_limit 70,lineage charging_control_enabled 1' ]
  printf 'settings:\n  charging_limit: false\n' > "$config"
  run normalize_settings "$config"
  [ "$status" -eq 0 ]
  [ "$(jq -r 'map([.key, .value] | join(" ")) | join(",")' <<< "$output")" = 'charging_control_enabled 0' ]
  for bad in 0 101 70.5 true '"80%"'
  do
    printf 'settings:\n  charging_limit: %s\n' "$bad" > "$config"
    run normalize_settings "$config"
    [ "$status" -ne 0 ]
  done
}

@test "lineage settings only report the keys that differ" {
  printf 'settings:\n  charging_limit: 80\n' > "$config"
  # Called indirectly by sync_settings.
  # shellcheck disable=SC2329
  adb() {
    case "$*" in
      *"name='charging_control_mode'"*) printf 'Row: 0 _id=1, name=charging_control_mode, value=3\n' ;;
      *"name='charging_control_charging_limit'"*) printf 'Row: 0 _id=2, name=charging_control_charging_limit, value=70\n' ;;
      *"name='charging_control_enabled'"*) printf 'No result found.\n' ;;
      *) return 1 ;;
    esac
  }
  run sync_settings "$config" device 0 1
  [ "$status" -eq 0 ]
  [[ "$output" != *'charging_control_mode'* ]]
  [[ "$output" == *'Would update LineageOS setting charging_control_charging_limit'* ]]
  [[ "$output" == *'Would update LineageOS setting charging_control_enabled'* ]]
}

@test "lineage settings are skipped with a warning without LineageOS" {
  printf 'settings:\n  charging_limit: 80\n' > "$config"
  # Called indirectly by sync_settings.
  # shellcheck disable=SC2329
  adb() { printf 'Error: Could not find provider: lineagesettings\n'; }
  run sync_settings "$config" device 0 ""
  [ "$status" -eq 0 ]
  [[ "$output" == *'Not a LineageOS device: skipping lineage.charging_control_enabled'* ]]
}
