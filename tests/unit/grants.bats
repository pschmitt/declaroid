#!/usr/bin/env bats

# The fake root shell below answers like Magisk's `magisk --sqlite` from a
# state file, and the tests read MODULES_CHANGED_COUNT in the same shell that
# changed it.
# shellcheck disable=SC2001,SC2030,SC2031,SC2329

bats_require_minimum_version 1.5.0

load helpers/load_declaroid

setup() {
  load_declaroid

  # Stand-ins for the adb-facing helpers (defined after load_declaroid, see
  # module_state.bats). Magisk's table is the file "policies" (uid policy).
  grants_pkg_uid() {
    case "$3" in
      com.example.a) printf '10001\n' ;;
      com.example.b) printf '10002\n' ;;
    esac
  }
  run_root_shell() {
    local cmd="$2" uid
    printf '%s\n' "$cmd" >> "$BATS_TEST_TMPDIR/log"
    case "$cmd" in
      "echo ok")
        printf 'ok\n'
        ;;
      *"SELECT uid,policy"*)
        sed 's/^\([0-9]*\) \([0-9]*\)$/uid=\1|policy=\2/' "$BATS_TEST_TMPDIR/policies"
        ;;
      *"INSERT OR IGNORE"*)
        uid="$(sed 's/.*VALUES(\([0-9]*\),.*/\1/' <<< "$cmd")"
        grep -q "^$uid " "$BATS_TEST_TMPDIR/policies" || printf '%s 1\n' "$uid" >> "$BATS_TEST_TMPDIR/policies"
        ;;
      *"UPDATE policies"*)
        uid="$(sed 's/.*WHERE uid=\([0-9]*\).*/\1/' <<< "$cmd")"
        sed -i "s/^$uid .*/$uid 2/" "$BATS_TEST_TMPDIR/policies"
        ;;
      *"DELETE FROM policies"*)
        uid="$(sed 's/.*WHERE uid=\([0-9]*\) .*/\1/' <<< "$cmd")"
        sed -i "/^$uid 2\$/d" "$BATS_TEST_TMPDIR/policies"
        ;;
    esac
  }
  adb() { printf 'package:com.example.a uid:10001\npackage:com.example.b uid:10002\npackage:other.app uid:10050\n'; }
  : > "$BATS_TEST_TMPDIR/policies"
  MODULES_CHANGED_COUNT=0
}

@test "resolve_config: root.grants is the union of imports and config" {
  cat > "$BATS_TEST_TMPDIR/base.yaml" <<'YAML'
root:
  grants: [com.example.a, com.example.b]
YAML
  cat > "$BATS_TEST_TMPDIR/dev.yaml" <<YAML
imports: [base.yaml]
root:
  framework: magisk
  grants: [com.example.b, com.example.c]
YAML

  run resolve_config "$BATS_TEST_TMPDIR/dev.yaml"
  [ "$status" -eq 0 ]
  run yq -r '.root.grants | join(" ")' "$output"
  [ "$output" = "com.example.a com.example.b com.example.c" ]
}

@test "app rootGrant adds packages to explicit grants without duplicates" {
  cat > "$BATS_TEST_TMPDIR/c.yaml" <<'YAML'
root:
  grants: [com.example.a]
apps:
  - pkg: com.example.a
    rootGrant: true
  - pkg: com.example.b
    rootGrant: true
  - pkg: com.example.c
    rootGrant: false
YAML
  grants_configured "$BATS_TEST_TMPDIR/c.yaml"
  run grants_pkgs "$BATS_TEST_TMPDIR/c.yaml"
  [ "$status" -eq 0 ]
  [ "$output" = $'com.example.a\ncom.example.b' ]
}

@test "app rootGrant alone configures grants; false alone does not" {
  printf 'apps:\n  - pkg: com.example.a\n    rootGrant: true\n' > "$BATS_TEST_TMPDIR/c.yaml"
  grants_configured "$BATS_TEST_TMPDIR/c.yaml"
  [ "$(grants_pkgs "$BATS_TEST_TMPDIR/c.yaml")" = com.example.a ]
  printf 'apps:\n  - pkg: com.example.a\n    rootGrant: false\n' > "$BATS_TEST_TMPDIR/c.yaml"
  run ! grants_configured "$BATS_TEST_TMPDIR/c.yaml"
}

@test "an app override replaces an imported rootGrant" {
  cat > "$BATS_TEST_TMPDIR/base.yaml" <<'YAML'
apps:
  - pkg: com.example.a
    rootGrant: true
YAML
  cat > "$BATS_TEST_TMPDIR/c.yaml" <<'YAML'
imports: [base.yaml]
apps:
  - pkg: com.example.a
    rootGrant: false
YAML
  local resolved
  resolved="$(resolve_config "$BATS_TEST_TMPDIR/c.yaml")"
  run ! grants_configured "$resolved"
}

@test "apatch_package_config_render: grants, adds and keeps other columns" {
  local content=$'pkg,exclude,allow,uid,to_uid,sctx\nold.app,1,0,10009,0,u:r:x:s0\nkeep.app,0,1,10010,0,u:r:magisk:s0'

  run apatch_package_config_render "$content" "old.app=10099 new.app=10020" ""
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "pkg,exclude,allow,uid,to_uid,sctx" ]
  [ "${lines[1]}" = "old.app,1,1,10099,0,u:r:x:s0" ]
  [ "${lines[2]}" = "keep.app,0,1,10010,0,u:r:magisk:s0" ]
  [ "${lines[3]}" = "new.app,0,1,10020,0,u:r:magisk:s0" ]
}

@test "apatch_package_config_render: revoke only touches lines not wanted" {
  local content=$'pkg,exclude,allow,uid,to_uid,sctx\nkeep.app,0,1,10010,0,u:r:magisk:s0\nother.app,0,1,10011,0,u:r:magisk:s0'

  run apatch_package_config_render "$content" "keep.app=10010" 1
  [ "${lines[1]}" = "keep.app,0,1,10010,0,u:r:magisk:s0" ]
  [ "${lines[2]}" = "other.app,0,0,10011,0,u:r:magisk:s0" ]
}

@test "apatch_package_config_render: an empty file gets the header" {
  run apatch_package_config_render "" "a=1" ""
  [ "${lines[0]}" = "pkg,exclude,allow,uid,to_uid,sctx" ]
  [ "${lines[1]}" = "a,0,1,1,0,u:r:magisk:s0" ]
}

@test "sync_grants: Magisk grant is live, idempotent and leaves other grants alone" {
  printf '10050 2\n' > "$BATS_TEST_TMPDIR/policies"
  printf 'root:\n  grants: [com.example.a]\n' > "$BATS_TEST_TMPDIR/c.yaml"

  run sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev magisk 0 "" "" 1
  [ "$status" -eq 0 ]
  [ "$(grep -c '^10001 2$' "$BATS_TEST_TMPDIR/policies")" -eq 1 ]
  grep -q '^10050 2$' "$BATS_TEST_TMPDIR/policies"

  sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev magisk 0 "" "" 1
  [ "$(wc -l < "$BATS_TEST_TMPDIR/policies")" -eq 2 ]
  [ "$MODULES_CHANGED_COUNT" -eq 0 ]
}

@test "sync_grants: --enforce revokes other Magisk grants" {
  printf '10050 2\n10001 1\n' > "$BATS_TEST_TMPDIR/policies"
  printf 'root:\n  grants: [com.example.a]\n' > "$BATS_TEST_TMPDIR/c.yaml"

  run sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev magisk 0 "" 1 1
  [ "$status" -eq 0 ]
  run ! grep -q '^10050 ' "$BATS_TEST_TMPDIR/policies"
  grep -q '^10001 2$' "$BATS_TEST_TMPDIR/policies"
}

@test "sync_grants: --dry-run changes nothing" {
  printf 'root:\n  grants: [com.example.a]\n' > "$BATS_TEST_TMPDIR/c.yaml"

  run sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev magisk 0 1 "" 1
  [ "$status" -eq 0 ]
  [ ! -s "$BATS_TEST_TMPDIR/policies" ]
}

@test "sync_grants: an app that is not installed is skipped" {
  printf 'root:\n  grants: [com.example.missing]\n' > "$BATS_TEST_TMPDIR/c.yaml"

  run sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev magisk 0 "" "" 1
  [ "$status" -eq 0 ]
  [ ! -s "$BATS_TEST_TMPDIR/policies" ]
}

@test "sync_grants: KernelSU grants and revokes requested profiles" {
  printf 'com.example.b 10002\n' > "$BATS_TEST_TMPDIR/ksu"
  kernelsu_policy() {
    case "$2" in
      list) cat "$BATS_TEST_TMPDIR/ksu" ;;
      grant) printf '%s %s\n' "$4" "$3" >> "$BATS_TEST_TMPDIR/ksu" ;;
      revoke) sed -i "/^$4 $3\$/d" "$BATS_TEST_TMPDIR/ksu" ;;
    esac
  }
  printf 'root:\n  grants: [com.example.a]\n' > "$BATS_TEST_TMPDIR/c.yaml"
  run sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev kernelsu 0 "" 1 1
  [ "$status" -eq 0 ]
  [ "$(cat "$BATS_TEST_TMPDIR/ksu")" = 'com.example.a 10001' ]
}

@test "sync_grants: KernelSU does not mutate when allowlist reading fails" {
  kernelsu_policy() {
    [[ "$2" == list ]] && return 1
    printf 'unexpected mutation\n' >> "$BATS_TEST_TMPDIR/log"
  }
  printf 'root:\n  grants: [com.example.a]\n' > "$BATS_TEST_TMPDIR/c.yaml"
  run sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev kernelsu 0 "" 1 1
  [ "$status" -ne 0 ]
  run ! grep -q 'unexpected mutation' "$BATS_TEST_TMPDIR/log"
}

@test "sync_grants: APatch without a superkey asks for a reboot" {
  run_root_shell() {
    case "$2" in
      "echo ok") printf 'ok\n' ;;
      "cat /data/adb/ap/package_config") cat "$BATS_TEST_TMPDIR/package_config" ;;
    esac
  }
  printf 'pkg,exclude,allow,uid,to_uid,sctx\n' > "$BATS_TEST_TMPDIR/package_config"
  apatch_package_config_write() { printf '%s\n' "$2" > "$BATS_TEST_TMPDIR/package_config"; }
  printf 'root:\n  grants: [com.example.a]\n' > "$BATS_TEST_TMPDIR/c.yaml"

  run sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev apatch 0 "" "" 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"reboot dev"* ]]
  [[ "$output" == *"root.superkey_file"* ]]
}

@test "sync_grants: APatch with a superkey applies live and needs no reboot" {
  run_root_shell() {
    case "$2" in
      "echo ok") printf 'ok\n' ;;
      "cat /data/adb/ap/package_config") cat "$BATS_TEST_TMPDIR/package_config" ;;
    esac
  }
  printf 'pkg,exclude,allow,uid,to_uid,sctx\n' > "$BATS_TEST_TMPDIR/package_config"
  apatch_package_config_write() { printf '%s\n' "$2" > "$BATS_TEST_TMPDIR/package_config"; }
  apatch_live_grant() { printf '%s\n' "$2"; }
  printf 'root:\n  superkey_file: /key\n  grants: [com.example.a]\n' > "$BATS_TEST_TMPDIR/c.yaml"

  run sync_grants "$BATS_TEST_TMPDIR/c.yaml" dev apatch 0 "" "" 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"live"* ]]
  [[ "$output" != *"reboot dev"* ]]
}

@test "apatch_live_grant: no key file attempts nothing" {
  run apatch_live_grant dev "10001" ""
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run apatch_live_grant dev "10001" "$BATS_TEST_TMPDIR/missing"
  [[ "$output" == *"not a readable"* ]]
}
