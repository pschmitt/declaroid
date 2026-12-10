#!/usr/bin/env bats

# The fake Vector CLI below parses its command line with sed on purpose
# (readable patterns), and the tests read MODULES_CHANGED_COUNT in the
# same test shell that changed it.
# shellcheck disable=SC2001,SC2013,SC2030,SC2031

load helpers/load_declaroid

setup() {
  load_declaroid

  # Stand-in for run_root_shell (defined after load_declaroid, see
  # module_state.bats): answers like Vector's CLI from the state files in
  # $BATS_TEST_TMPDIR and records every command to $ROOT_SHELL_LOG.
  # shellcheck disable=SC2329
  run_root_shell() {
    local cmd="$2" pkg
    printf '%s\n' "$cmd" >> "$ROOT_SHELL_LOG"
    case "$cmd" in
      *"[ -x "*)
        [[ "${FAKE_NO_CLI:-}" == 1 ]] || printf 'yes\n'
        ;;
      *"'modules' 'ls'"*)
        printf '{"data":['
        sed 's/^\(.*\) \(.*\)$/{"PACKAGE":"\1","UID":1,"STATUS":"\2"},/' "$BATS_TEST_TMPDIR/modules" | tr -d '\n' | sed 's/,$//'
        printf '],"success":true}\n'
        ;;
      *"'modules' 'enable' "* | *"'modules' 'disable' "*)
        pkg="$(sed "s/.*'modules' '[a-z]*' '\([^']*\)'.*/\1/" <<< "$cmd")"
        local state=enabled
        [[ "$cmd" == *"'disable'"* ]] && state=disabled
        sed -i "s/^$pkg .*/$pkg $state/" "$BATS_TEST_TMPDIR/modules"
        printf '{"success":true}\n'
        ;;
      *"'scope' 'ls' "*)
        pkg="$(sed "s/.*'scope' 'ls' '\([^']*\)'.*/\1/" <<< "$cmd")"
        printf '{"data":['
        { grep "^$pkg " "$BATS_TEST_TMPDIR/scopes" || true; } | awk '{ split($2, a, "/"); printf "%s{\"APP_PACKAGE\":\"%s\",\"USER_ID\":%s}", (n++ ? "," : ""), a[1], a[2] }'
        printf '],"success":true}\n'
        ;;
      *"'scope' 'set' "*)
        pkg="$(sed "s/.*'scope' 'set' '\([^']*\)'.*/\1/" <<< "$cmd")"
        sed -i "/^$pkg /d" "$BATS_TEST_TMPDIR/scopes"
        local entry
        for entry in $(sed "s/.*'scope' 'set' '[^']*'//; s/'//g" <<< "$cmd")
        do
          printf '%s %s\n' "$pkg" "$entry" >> "$BATS_TEST_TMPDIR/scopes"
        done
        printf '{"success":true}\n'
        ;;
    esac
  }

  ROOT_SHELL_LOG="$BATS_TEST_TMPDIR/root_shell.log"
  : > "$ROOT_SHELL_LOG"
  printf '%s\n' \
    'io.github.lsposed.disableflagsecure disabled' \
    'org.example.enableonly disabled' \
    'org.example.off enabled' > "$BATS_TEST_TMPDIR/modules"
  printf '%s\n' 'io.github.lsposed.disableflagsecure com.android.systemui/0' > "$BATS_TEST_TMPDIR/scopes"
  MODULES_CHANGED_COUNT=0
  DRY_RUN=""
}

@test "xposed_rows: defaults, user 0 and sorted scopes" {
  run xposed_rows "$(fixture xposed.yaml)"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 4 ]
  [ "${lines[0]}" = "io.github.lsposed.disableflagsecure${ROW_SEP}true${ROW_SEP}true${ROW_SEP}com.android.systemui/0 system/0" ]
  [ "${lines[1]}" = "org.example.enableonly${ROW_SEP}true${ROW_SEP}false${ROW_SEP}" ]
  [ "${lines[2]}" = "org.example.off${ROW_SEP}false${ROW_SEP}true${ROW_SEP}com.example.app/10" ]
  [ "${lines[3]}" = "org.example.missing${ROW_SEP}true${ROW_SEP}true${ROW_SEP}" ]
}

@test "sync_xposed_modules: converges state and scopes, skips unknown modules" {
  sync_xposed_modules "$(fixture xposed.yaml)" fake-device > "$BATS_TEST_TMPDIR/out" 2>&1
  grep -qx 'io.github.lsposed.disableflagsecure enabled' "$BATS_TEST_TMPDIR/modules"
  grep -qx 'org.example.enableonly enabled' "$BATS_TEST_TMPDIR/modules"
  grep -qx 'org.example.off disabled' "$BATS_TEST_TMPDIR/modules"
  run sort "$BATS_TEST_TMPDIR/scopes"
  [ "$output" = $'io.github.lsposed.disableflagsecure com.android.systemui/0\nio.github.lsposed.disableflagsecure system/0\norg.example.off com.example.app/10' ]
  grep -q 'org.example.missing is not an Xposed module' "$BATS_TEST_TMPDIR/out"
  # 3 state changes + 2 scope changes
  [ "$MODULES_CHANGED_COUNT" -eq 5 ]
}

@test "sync_xposed_modules: a converged device changes nothing" {
  sync_xposed_modules "$(fixture xposed.yaml)" fake-device > /dev/null 2>&1
  MODULES_CHANGED_COUNT=0
  : > "$ROOT_SHELL_LOG"
  sync_xposed_modules "$(fixture xposed.yaml)" fake-device > /dev/null 2>&1
  [ "$MODULES_CHANGED_COUNT" -eq 0 ]
  run grep -cE "'(enable|disable|set)'" "$ROOT_SHELL_LOG"
  [ "$output" -eq 0 ]
}

@test "sync_xposed_modules: --dry-run changes nothing" {
  # shellcheck disable=SC2034 # read by sync_xposed_modules
  DRY_RUN=1
  sync_xposed_modules "$(fixture xposed.yaml)" fake-device > "$BATS_TEST_TMPDIR/out" 2>&1
  grep -q 'would enable Xposed module io.github.lsposed.disableflagsecure' "$BATS_TEST_TMPDIR/out"
  grep -q 'would set the scope of Xposed module io.github.lsposed.disableflagsecure to: com.android.systemui/0 system/0' "$BATS_TEST_TMPDIR/out"
  grep -qx 'io.github.lsposed.disableflagsecure disabled' "$BATS_TEST_TMPDIR/modules"
  [ "$MODULES_CHANGED_COUNT" -eq 0 ]
}

@test "sync_xposed_modules: no Vector CLI is a warning, not a failure" {
  FAKE_NO_CLI=1
  run sync_xposed_modules "$(fixture xposed.yaml)" fake-device
  [ "$status" -eq 0 ]
  [[ "$output" == *"No Vector/LSPosed CLI"* ]]
}

@test "xposed_cli: quotes every argument for the root shell" {
  run xposed_cli fake-device scope set "it's" a/0
  grep -qF "/data/adb/lspd/cli --json 'scope' 'set' 'it'\\''s' 'a/0'" "$ROOT_SHELL_LOG"
}
