#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
  DIR="$BATS_TEST_TMPDIR"
  cat > "$DIR/shared.yaml" <<'YAML'
apps:
  - name: Shared App
    pkg: com.example.shared
    store: fdroid
  - name: Both
    pkg: com.example.both
    store: gplay
YAML
  cat > "$DIR/dev.yaml" <<'YAML'
device: fake
store: gplay
imports:
  - shared.yaml
keep:
  - com.example.keepme*
apps:
  - name: Gh App
    pkg: com.example.gh
    store: github
    repo: owner/repo
    asset: arm64.*\.apk$
    token: SECRET-DO-NOT-LEAK
  - name: Both
    pkg: com.example.both
    store: url
    url: https://example.org/both.apk
  - name: Plain
    pkg: com.example.plain
YAML
  cat > "$DIR/dev.lock.json" <<'JSON'
{"version":1,"apps":{"com.example.gh":{"store":"github","url":"https://github.com/owner/repo/releases/download/v1/arm64.apk","sha256":"aa","version":"v1"}}}
JSON
}

@test "show_detail_json: a configured app with its lock entry" {
  run show_detail_json "$DIR/dev.yaml" "$DIR/dev.yaml" com.example.gh
  [ "$status" -eq 0 ]
  [ "$(jq -r '.configured' <<< "$output")" = true ]
  [ "$(jq -r '.config.store' <<< "$output")" = github ]
  [ "$(jq -r '.config.repo' <<< "$output")" = owner/repo ]
  [ "$(jq -r '.lock.version' <<< "$output")" = v1 ]
  [ "$(jq -r '.lock_file' <<< "$output")" = "$DIR/dev.lock.json" ]
  [ "$(jq -r '.origin' <<< "$output")" = "$DIR/dev.yaml" ]
}

@test "show_detail_json: only the described fields, never an unknown key" {
  run show_detail_json "$DIR/dev.yaml" "$DIR/dev.yaml" com.example.gh
  [[ "$output" != *SECRET-DO-NOT-LEAK* ]]
  [ "$(jq -r '.config | has("token")' <<< "$output")" = false ]
}

@test "show_detail_json: an imported app keeps its store and names its import as origin" {
  local resolved
  resolved="$(resolve_config "$DIR/dev.yaml")"
  run show_detail_json "$resolved" "$DIR/dev.yaml" com.example.shared
  [ "$(jq -r '.config.store' <<< "$output")" = fdroid ]
  [ "$(jq -r '.origin' <<< "$output")" = "$DIR/shared.yaml" ]
}

@test "show_detail_json: an app without a store gets the config's default" {
  run show_detail_json "$DIR/dev.yaml" "$DIR/dev.yaml" com.example.plain
  [ "$(jq -r '.config.store' <<< "$output")" = gplay ]
}

@test "show_detail_json: the last file listing the app wins as origin" {
  local resolved
  resolved="$(resolve_config "$DIR/dev.yaml")"
  run show_detail_json "$resolved" "$DIR/dev.yaml" com.example.both
  [ "$(jq -r '.origin' <<< "$output")" = "$DIR/dev.yaml" ]
  [ "$(jq -r '.config.store' <<< "$output")" = url ]
  [ "$(jq -r '.lock' <<< "$output")" = null ]
}

@test "show_detail_json: an app outside the config, protected by keep" {
  run show_detail_json "$DIR/dev.yaml" "$DIR/dev.yaml" com.example.keepme.x
  [ "$status" -eq 0 ]
  [ "$(jq -r '.configured' <<< "$output")" = false ]
  [ "$(jq -r '.keep' <<< "$output")" = true ]
  [ "$(jq -r '.config' <<< "$output")" = null ]
  [ "$(jq -r '.origin' <<< "$output")" = null ]
}

@test "show_detail_json: no lock file at all" {
  rm "$DIR/dev.lock.json"
  run show_detail_json "$DIR/dev.yaml" "$DIR/dev.yaml" com.example.gh
  [ "$(jq -r '.lock' <<< "$output")" = null ]
  [ "$(jq -r '.lock_file' <<< "$output")" = "" ]
}

@test "cmd_show: human output lists the facts" {
  run cmd_show -c "$DIR/dev.yaml" com.example.gh
  [ "$status" -eq 0 ]
  [[ "$output" == *"store: github"* ]]
  [[ "$output" == *"repo: owner/repo"* ]]
  [[ "$output" == *"lock.version: v1"* ]]
}

@test "cmd_show: rejects a bad package id" {
  run cmd_show -c "$DIR/dev.yaml" "not a pkg"
  [ "$status" -eq 2 ]
}
