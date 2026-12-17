#!/usr/bin/env bats

load helpers/load_declaroid

# fetch and lock for the APKs that are one file named <pkg>.apk: a URL entry
# (github, url, fdroid, izzyondroid) or a local file.

not_called() { ! grep -q -- "$1" "$CALLS"; }

setup() {
  load_declaroid
  CALLS="$BATS_TEST_TMPDIR/calls"
  : > "$CALLS"
  APK="$BATS_TEST_TMPDIR/remote.apk"
  printf 'the apk' > "$APK"
  HEX="$(sha256sum "$APK" | cut -d' ' -f1)"
  VALID=""
  REALISE=""

  # shellcheck disable=SC2329
  nix-store() {
    printf 'nix-store %s\n' "$*" >> "$CALLS"
    case "$1" in
      --print-fixed-path)
        # --print-fixed-path sha256 HEX NAME  (flat: no --recursive)
        [[ "$2" == sha256 ]] || return 1
        printf '/nix/store/fakehash-%s\n' "$4"
        ;;
      --check-validity)
        [[ -n "$VALID" ]]
        ;;
      --realise)
        [[ -n "$REALISE" ]]
        ;;
      --add-fixed)
        # --add-fixed sha256 FILE: the name is the file's
        printf '/nix/store/fakehash-%s\n' "$(basename "$3")"
        ;;
    esac
  }
  # only the dependency check of cmd_fetch looks for it
  # shellcheck disable=SC2329
  nix() { :; }
  # shellcheck disable=SC2329
  curl() {
    printf 'curl %s\n' "$*" >> "$CALLS"
    [[ -z "${FAKE_FAIL:-}" ]] || return 1
    local out="" prev="" a
    for a in "$@"
    do
      [[ "$prev" == --output ]] && out="$a"
      prev="$a"
    done
    cp "${FAKE_REMOTE:-$APK}" "$out"
  }

  LOCK="$BATS_TEST_TMPDIR/phone.lock.json"
  LOCAL="$BATS_TEST_TMPDIR/hyperion.apk"
  cp "$APK" "$LOCAL"
  jq -n --arg hex "$HEX" --arg hash "$(hex_to_sri "$HEX")" --arg path "$LOCAL" '{version: 1, apps: {
    "com.example.gh": {store: "github", url: "https://example.org/a.apk", sha256: $hex, version: "latest"},
    "com.example.fd": {store: "fdroid", url: "https://f-droid.org/repo/fd_1.apk", sha256: $hex},
    "projekt.hyperion.dock": {store: "local", hash: $hash, path: $path}}}' > "$LOCK"
}

@test "hex_to_sri and sri_to_hex round trip" {
  [ "$(sri_to_hex "$(hex_to_sri "$HEX")")" = "$HEX" ]
  [[ "$(hex_to_sri "$HEX")" == sha256-* ]]
}

@test "flat_store_path: <pkg>.apk with the hex hash, flat" {
  run flat_store_path com.example.gh.apk "$HEX"
  [ "$output" = /nix/store/fakehash-com.example.gh.apk ]
  grep -qx "nix-store --print-fixed-path sha256 $HEX com.example.gh.apk" "$CALLS"
  run flat_store_path x.apk nothex
  [ "$status" -eq 1 ]
}

@test "fetch: a URL entry that is valid is skipped, nothing downloaded" {
  VALID=1
  run cmd_fetch "$LOCK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"/3] com.example.gh.apk (com.example.gh)"* ]]
  [[ "$output" == *"3 app(s) in the Nix store"* ]]
  not_called '^curl'
  not_called '--add-fixed'
}

@test "fetch: substituted from a cache" {
  REALISE=1
  run cmd_fetch "$LOCK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"substituted"* ]]
  not_called '^curl'
}

@test "fetch: else the URL is downloaded, checked and added; a local file is copied" {
  run cmd_fetch "$LOCK"
  [ "$status" -eq 0 ]
  grep -q 'curl .*https://example.org/a.apk' "$CALLS"
  grep -q -- '--add-fixed sha256 .*/com.example.gh.apk$' "$CALLS"
  grep -q -- '--add-fixed sha256 .*/projekt.hyperion.dock.apk$' "$CALLS"
  # the temporary downloads are gone
  [ -z "$(find "$CACHE_ROOT" -mindepth 1 -name 'fetch.*' 2>/dev/null)" ]
}

@test "fetch: a URL that serves another file than the lock says: upstream changed" {
  printf 'a newer build' > "$BATS_TEST_TMPDIR/new.apk"
  FAKE_REMOTE="$BATS_TEST_TMPDIR/new.apk" run cmd_fetch "$LOCK"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Upstream changed; re-run declaroid lock"* ]]
  [[ "$output" == *"com.example.gh.apk"* ]]
}

@test "fetch: a local file that changed is refused" {
  printf 'edited' > "$LOCAL"
  run cmd_fetch "$LOCK"
  [ "$status" -eq 1 ]
  [[ "$output" == *"The file changed; re-run declaroid lock"* ]]
}

@test "fetch: a local file that is not there is a clear error, others still go on" {
  rm "$LOCAL"
  run cmd_fetch "$LOCK"
  [ "$status" -eq 1 ]
  [[ "$output" == *"is not in the store or any binary cache, and its file ($LOCAL) is not here"* ]]
  [[ "$output" == *"Could not provide 1 of 3 app(s)"* ]]
  grep -q -- '--add-fixed sha256 .*/com.example.gh.apk$' "$CALLS"
}

@test "fetch: --push pushes every path of the lock, also the ones already there" {
  VALID=1
  # shellcheck disable=SC2329
  niks3() { cat > "$BATS_TEST_TMPDIR/pushed"; }
  run cmd_fetch --push "$LOCK"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$BATS_TEST_TMPDIR/pushed")" -eq 3 ]
  grep -qx /nix/store/fakehash-projekt.hyperion.dock.apk "$BATS_TEST_TMPDIR/pushed"
}

@test "fetch: a failed download is listed" {
  FAKE_FAIL=1
  run cmd_fetch "$LOCK"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Failed to download https://example.org/a.apk"* ]]
  [[ "$output" == *"com.example.fd.apk"* ]]
}

@test "fetch: --dry-run adds nothing" {
  run cmd_fetch -k "$LOCK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"would add com.example.gh.apk"* ]]
  not_called '^curl'
  not_called '--add-fixed'
}

# lock

@test "lock_cache_apk: adds the download to the store under <pkg>.apk, once" {
  run lock_cache_apk com.example.gh "$HEX" https://example.org/a.apk
  [ "$status" -eq 0 ]
  [[ "$output" == *"stored as /nix/store/fakehash-com.example.gh.apk"* ]]
  grep -q -- '--add-fixed sha256 .*/com.example.gh.apk$' "$CALLS"
  : > "$CALLS"
  VALID=1 run lock_cache_apk com.example.gh "$HEX" https://example.org/a.apk
  [[ "$output" == *"already in the store"* ]]
  not_called '^curl'
}

@test "lock_cache_apk: a file with another hash than pinned is not added" {
  printf 'x' > "$BATS_TEST_TMPDIR/other.apk"
  FAKE_REMOTE="$BATS_TEST_TMPDIR/other.apk" run lock_cache_apk com.example.gh "$HEX" https://example.org/a.apk
  [ "$status" -eq 1 ]
  [[ "$output" == *"not the pinned"* ]]
  not_called '--add-fixed'
}

@test "lock: a local file is pinned by its hash and added to the store" {
  mkdir -p "$BATS_TEST_TMPDIR/d"
  printf 'apps:\n  - name: Dock\n    pkg: projekt.hyperion.dock\n    store: local\n    path: %s\n' "$LOCAL" > "$BATS_TEST_TMPDIR/d/phone.yaml"
  run cmd_lock -c "$BATS_TEST_TMPDIR/d/phone.yaml"
  [ "$status" -eq 0 ]
  lock="$BATS_TEST_TMPDIR/d/phone.lock.json"
  [ "$(jq -c '.apps["projekt.hyperion.dock"]' "$lock")" = "{\"hash\":\"$(hex_to_sri "$HEX")\",\"path\":\"$LOCAL\",\"store\":\"local\"}" ]
  grep -q -- '--add-fixed sha256 .*/projekt.hyperion.dock.apk$' "$CALLS"
}

@test "lock: a configured sha256 that does not match the local file fails it" {
  mkdir -p "$BATS_TEST_TMPDIR/d"
  printf 'apps:\n  - name: Dock\n    pkg: projekt.hyperion.dock\n    store: local\n    path: %s\n    sha256: %s\n' "$LOCAL" "$(printf '0%.0s' {1..64})" > "$BATS_TEST_TMPDIR/d/phone.yaml"
  run cmd_lock -c "$BATS_TEST_TMPDIR/d/phone.yaml"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not the configured"* ]]
}

@test "lock: a local file that is missing keeps the entry of the last lock, else fails" {
  mkdir -p "$BATS_TEST_TMPDIR/d"
  printf 'apps:\n  - name: Dock\n    pkg: projekt.hyperion.dock\n    store: local\n    path: %s/gone.apk\n' "$BATS_TEST_TMPDIR" > "$BATS_TEST_TMPDIR/d/phone.yaml"
  lock="$BATS_TEST_TMPDIR/d/phone.lock.json"
  run cmd_lock -c "$BATS_TEST_TMPDIR/d/phone.yaml"
  [ "$status" -eq 1 ]
  printf '{"version":1,"apps":{"projekt.hyperion.dock":{"store":"local","hash":"sha256-old=","path":"x"}}}\n' > "$lock"
  run cmd_lock -c "$BATS_TEST_TMPDIR/d/phone.yaml"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.apps["projekt.hyperion.dock"].hash' "$lock")" = sha256-old= ]
}

@test "lock: a local glob or directory is still not locked" {
  mkdir -p "$BATS_TEST_TMPDIR/d" "$BATS_TEST_TMPDIR/splits"
  printf 'apps:\n  - name: A\n    pkg: a.b\n    store: local\n    path: %s\n  - name: B\n    pkg: c.d\n    store: local\n    path: %s/*.apk\n' "$BATS_TEST_TMPDIR/splits" "$BATS_TEST_TMPDIR/splits" > "$BATS_TEST_TMPDIR/d/phone.yaml"
  run cmd_lock -c "$BATS_TEST_TMPDIR/d/phone.yaml"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.apps | length' "$BATS_TEST_TMPDIR/d/phone.lock.json")" -eq 0 ]
}

@test "push_by_default: only DECLAROID_PUSH 1/true/yes/on" {
  run push_by_default
  [ "$status" -eq 1 ]
  DECLAROID_PUSH=0 run push_by_default
  [ "$status" -eq 1 ]
  local v
  for v in 1 true yes on
  do
    DECLAROID_PUSH="$v" run push_by_default
    [ "$status" -eq 0 ]
  done
}

@test "fetch: DECLAROID_PUSH=1 pushes without --push" {
  VALID=1
  # shellcheck disable=SC2329
  niks3() { cat > "$BATS_TEST_TMPDIR/pushed"; }
  DECLAROID_PUSH=1 run cmd_fetch "$LOCK"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$BATS_TEST_TMPDIR/pushed")" -eq 3 ]
}

@test "fetch: --no-push beats DECLAROID_PUSH=1" {
  VALID=1
  # shellcheck disable=SC2329
  niks3() { cat > "$BATS_TEST_TMPDIR/pushed"; }
  DECLAROID_PUSH=1 run cmd_fetch --no-push "$LOCK"
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/pushed" ]
}

@test "fetch: without DECLAROID_PUSH nothing is pushed" {
  VALID=1
  # shellcheck disable=SC2329
  niks3() { cat > "$BATS_TEST_TMPDIR/pushed"; }
  run cmd_fetch "$LOCK"
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/pushed" ]
}

@test "lock_cache_apk: pushes a newly stored APK only when LOCK_PUSH is set" {
  # shellcheck disable=SC2329
  niks3() { cat >> "$BATS_TEST_TMPDIR/pushed"; }
  curl_url=https://example.org/a.apk
  LOCK_PUSH="" run lock_cache_apk com.example.gh "$HEX" "$curl_url"
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/pushed" ]
  LOCK_PUSH=1 run lock_cache_apk com.example.gh "$HEX" "$curl_url"
  [ "$status" -eq 0 ]
  grep -qx /nix/store/fakehash-com.example.gh.apk "$BATS_TEST_TMPDIR/pushed"
}

@test "push_store_paths: pins each path as PREFIX<name> only with DECLAROID_PUSH_PIN_PREFIX" {
  # shellcheck disable=SC2329
  niks3() { printf 'niks3 %s\n' "$*" >> "$BATS_TEST_TMPDIR/niks3"; cat > /dev/null; }
  printf '%s\n' /nix/store/aaa-com.x-1 /nix/store/bbb-com.y.apk | push_store_paths
  [ "$(cat "$BATS_TEST_TMPDIR/niks3")" = "niks3 push --stdin" ]
  : > "$BATS_TEST_TMPDIR/niks3"
  printf '%s\n' /nix/store/aaa-com.x-1 /nix/store/bbb-com.y.apk \
    | DECLAROID_PUSH_PIN_PREFIX=declaroid-apk- push_store_paths
  grep -qx 'niks3 push --stdin' "$BATS_TEST_TMPDIR/niks3"
  grep -qx 'niks3 pins create declaroid-apk-com.x-1 /nix/store/aaa-com.x-1' "$BATS_TEST_TMPDIR/niks3"
  grep -qx 'niks3 pins create declaroid-apk-com.y.apk /nix/store/bbb-com.y.apk' "$BATS_TEST_TMPDIR/niks3"
}
