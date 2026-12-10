#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
  CALLS="$BATS_TEST_TMPDIR/calls"
  : > "$CALLS"
  # 32 bytes of 0xab: the SRI hash and its hex form.
  HEX="$(printf 'ab%.0s' {1..32})"
  HASH="sha256-$(printf '\xab%.0s' {1..32} | base64)"
  STORE_PATH="/nix/store/fakehash-com.example.play-85124331"
  VALID=""
  REALISE=""

  # Stand-ins for nix, nix-store and the downloaders (a function wins over
  # a PATH binary).
  # shellcheck disable=SC2329
  nix-store() {
    printf 'nix-store %s\n' "$*" >> "$CALLS"
    case "$1" in
      --print-fixed-path)
        # --print-fixed-path --recursive sha256 HEX NAME
        printf '/nix/store/fakehash-%s\n' "$5"
        ;;
      --check-validity)
        [[ -n "$VALID" ]]
        ;;
      --realise)
        [[ -n "$REALISE" ]]
        ;;
      --add-fixed)
        # --add-fixed --recursive sha256 DIR
        printf '/nix/store/fakehash-%s\n' "$(basename "$4")"
        ;;
    esac
  }
  # shellcheck disable=SC2329
  nix() {
    printf 'nix %s\n' "$*" >> "$CALLS"
    printf '%s\n' "${FAKE_HASH:-$HASH}"
  }
  # shellcheck disable=SC2329
  gplaydl() {
    printf 'gplaydl %s\n' "$*" >> "$CALLS"
    [[ -z "${FAKE_FAIL:-}" ]] || return 1
    printf 'apk' > "$4/$2.apk"
  }
  # shellcheck disable=SC2329
  gplay-cli() {
    printf 'gplay-cli %s\n' "$*" >> "$CALLS"
    [[ -z "${FAKE_FAIL:-}" ]] || return 1
    local out="" prev="" a
    for a in "$@"
    do
      [[ "$prev" == -o ]] && out="$a"
      prev="$a"
    done
    printf 'apk' > "$out/$2.apk"
  }
  # shellcheck disable=SC2329
  sleep() { :; }
  # shellcheck disable=SC2034 # read by gplay_download_retry
  GPLAY_LOCK_TRIES=2

  LOCK="$BATS_TEST_TMPDIR/phone.lock.json"
  jq -n --arg hash "$HASH" '{version: 1, apps: {
    "com.example.play": {store: "gplay", versionCode: 85124331, arch: "arm64", hash: $hash},
    "com.example.cli": {store: "gplay", versionCode: 7, arch: "arm64", hash: $hash, backend: "gplay-cli"},
    "com.example.gh": {store: "github", url: "https://example.org/a.apk", sha256: "00"}}}' > "$LOCK"
}

# shellcheck disable=SC2329 # used by the tests
not_called() { ! grep -q -- "$1" "$CALLS"; }

@test "gplay_store_path: the name <pkg>-<versionCode> and the hash as hex" {
  run gplay_store_path com.example.play 85124331 "$HASH"
  [ "$status" -eq 0 ]
  [ "$output" = "$STORE_PATH" ]
  grep -qx "nix-store --print-fixed-path --recursive sha256 $HEX com.example.play-85124331" "$CALLS"
}

@test "gplay_store_path: rejects anything but an SRI sha256 hash" {
  run gplay_store_path com.example.play 1 "sha256:abc"
  [ "$status" -eq 1 ]
}

@test "fetch: a path that is valid already is left alone" {
  VALID=1
  run cmd_fetch "$LOCK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"/2] com.example.cli-7 (com.example.cli)"* ]]
  [[ "$output" == *"/2] com.example.play-85124331 (com.example.play)"* ]]
  [[ "$output" == *"already in the store"* ]]
  not_called 'gplay'
  not_called '--realise'
}

@test "fetch: a path a binary cache has is substituted, nothing is downloaded" {
  REALISE=1
  run cmd_fetch "$LOCK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"substituted"* ]]
  grep -q -- "--realise /nix/store/fakehash-com.example.play-85124331" "$CALLS"
  not_called 'gplay'
}

@test "fetch: else exactly that version code is downloaded with the entry's backend and added" {
  run cmd_fetch "$LOCK"
  [ "$status" -eq 0 ]
  grep -q "^gplaydl download com.example.play -o .*/com.example.play-85124331 -a arm64 -v 85124331$" "$CALLS"
  grep -q "^gplay-cli download com.example.cli 7 -o .* --no-bundle$" "$CALLS"
  grep -q -- "--add-fixed --recursive sha256 .*/com.example.play-85124331$" "$CALLS"
  [[ "$output" == *"added /nix/store/fakehash-com.example.play-85124331"* ]]
  [[ "$output" == *"2 Google Play app(s) in the Nix store"* ]]
  # the temporary download is gone
  [ -z "$(find "$CACHE_ROOT" -mindepth 1 -name 'fetch.*' 2>/dev/null)" ]
}

@test "fetch: a download with another hash than the lock is refused and not added" {
  FAKE_HASH="sha256-$(printf 'x%.0s' {1..43})="
  run cmd_fetch "$LOCK"
  [ "$status" -eq 1 ]
  [[ "$output" == *"the lock has $HASH"* ]]
  not_called '--add-fixed'
}

@test "fetch: failures are listed and make it fail, the others still go on" {
  FAKE_FAIL=1
  run cmd_fetch "$LOCK"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Could not provide 2 of 2 Google Play app(s)"* ]]
  [[ "$output" == *"com.example.play 85124331"* ]]
  [[ "$output" == *"com.example.cli 7"* ]]
  [[ "$output" == *"older version code often fails"* ]]
}

@test "fetch: --dry-run downloads and adds nothing" {
  run cmd_fetch --dry-run "$LOCK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"would download com.example.play 85124331"* ]]
  not_called 'gplay'
  not_called '--add-fixed'
}

@test "fetch: --push gives the added paths to niks3 on stdin" {
  # shellcheck disable=SC2329
  niks3() {
    printf 'niks3 %s\n' "$*" >> "$CALLS"
    cat > "$BATS_TEST_TMPDIR/pushed"
  }
  run cmd_fetch --push "$LOCK"
  [ "$status" -eq 0 ]
  grep -qx 'niks3 push --stdin' "$CALLS"
  [ "$(sort "$BATS_TEST_TMPDIR/pushed" | tr '\n' ' ')" = "/nix/store/fakehash-com.example.cli-7 /nix/store/fakehash-com.example.play-85124331 " ]
}

@test "fetch: --push without niks3 only warns" {
  command -v niks3 > /dev/null && skip "niks3 is installed"
  run cmd_fetch --push "$LOCK"
  [ "$status" -eq 0 ]
  [[ "$output" == *"niks3 is not on the PATH"* ]]
}

@test "fetch: a lock file without Play apps, and a missing one" {
  printf '{"version":1,"apps":{}}\n' > "$BATS_TEST_TMPDIR/empty.lock.json"
  run cmd_fetch "$BATS_TEST_TMPDIR/empty.lock.json"
  [ "$status" -eq 0 ]
  run cmd_fetch "$BATS_TEST_TMPDIR/nope.lock.json"
  [ "$status" -eq 2 ]
  [[ "$output" == *"Lock file not found"* ]]
}

@test "fetch: without a lock file, the one of the config" {
  printf 'apps: []\ndevice: x\n' > "$BATS_TEST_TMPDIR/phone.yaml"
  VALID=1
  run cmd_fetch -c "$BATS_TEST_TMPDIR/phone.yaml"
  [ "$status" -eq 0 ]
  [[ "$output" == *"com.example.play-85124331"* ]]
}

@test "fetch: an unsupported backend in the lock fails that entry" {
  jq '.apps["com.example.play"].backend = "nope"' "$LOCK" > "$LOCK.new"
  run cmd_fetch "$LOCK.new"
  [ "$status" -eq 1 ]
  [[ "$output" == *"unsupported Google Play backend nope"* ]]
}
