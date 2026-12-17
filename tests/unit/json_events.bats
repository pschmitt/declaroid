#!/usr/bin/env bats
# shellcheck disable=SC2016 # the bash -c bodies are meant to be single-quoted

load helpers/load_declaroid

setup() {
  load_declaroid
  OUT="$BATS_TEST_TMPDIR/events.jsonl"
  # emit_event writes to fd 9 (see json_stream_begin).
  # shellcheck disable=SC2034 # read by emit_event/log_*
  JSON_EVENTS=1
}

# shellcheck disable=SC2329 # invoked by name through the sourced script
adb() {
  printf 'package:com.example.installed versionCode:42\r\n'
  printf 'package:com.example.disabled versionCode:7\r\n'
}

@test "diff_rows_to_events: one app event per row, then a summary" {
  {
    printf 'Installed App\tcom.example.installed\tgplay\tinstalled\n'
    printf 'Missing App\tcom.example.missing\tfdroid\tmissing\n'
    printf 'Off App\tcom.example.disabled\tgithub\tdisabled\n'
    printf 'Gone\tcom.example.gone\tgplay\tremoved\n'
    printf 'com.example.extra\tcom.example.extra\t?\textra\n'
  } | diff_rows_to_events fake-device "" 9>"$OUT"

  [ "$(wc -l < "$OUT")" -eq 6 ]
  run jq -r 'select(.package == "com.example.installed") | "\(.action) \(.current) \(.installed)"' "$OUT"
  [ "$output" = "keep 42 true" ]
  run jq -r 'select(.package == "com.example.missing") | "\(.action) \(.current) \(.installed) \(.source)"' "$OUT"
  [ "$output" = "install null false fdroid" ]
  run jq -r 'select(.package == "com.example.extra") | .action' "$OUT"
  [ "$output" = "extra" ]
  run jq -c 'select(.event == "summary")' "$OUT"
  [ "$output" = '{"event":"summary","configured":4,"installed":1,"missing":1,"disabled":1,"unwanted":0,"removed":1,"extra":1,"kept":0}' ]
}

@test "modules_rows_to_events: modules, grants and a summary" {
  {
    printf 'Zygisk Next\tzygisksu\t1.5.3\tyes\tinstalled\n'
    printf 'Gone\tgone\t-\t-\tmissing\n'
  } | modules_rows_to_events fake-device magisk \
    "$(printf 'dev.example.app\t10307\tgranted\ndev.example.off\t-\tuninstalled')" 9>"$OUT"

  run jq -c 'select(.id == "zygisksu")' "$OUT"
  [ "$output" = '{"event":"module","name":"Zygisk Next","id":"zygisksu","version":"1.5.3","enabled":true,"state":"installed"}' ]
  run jq -c 'select(.id == "gone") | [.version, .enabled, .state]' "$OUT"
  [ "$output" = '["",null,"missing"]' ]
  run jq -c 'select(.event == "grant" and .state == "uninstalled") | .uid' "$OUT"
  [ "$output" = "null" ]
  run jq -c 'select(.event == "summary")' "$OUT"
  [ "$output" = '{"event":"summary","installed":1,"missing":1,"extra":0,"grants_granted":1,"grants_missing":0}' ]
}

@test "log_*: become log events while JSON_EVENTS is set" {
  { log_step "hello"; log_ok "fine"; log_warn "hmm"; log_error "bad"; } 9>"$OUT" 2>/dev/null

  run jq -r '"\(.level):\(.message)"' "$OUT"
  [ "${lines[0]}" = "info:hello" ]
  [ "${lines[1]}" = "info:fine" ]
  [ "${lines[2]}" = "warn:hmm" ]
  [ "${lines[3]}" = "error:bad" ]
}

@test "log_ok/log_skip: carry the terminal tag, other levels none" {
  { log_step "a"; log_ok "b"; log_skip "c"; log_warn "d"; } 9>"$OUT" 2>/dev/null

  run jq -r '.tag // "-"' "$OUT"
  [ "${lines[0]}" = "-" ]
  [ "${lines[1]}" = "OK" ]
  [ "${lines[2]}" = "SKP" ]
  [ "${lines[3]}" = "-" ]
}

@test "emit_event: ':KEY' takes raw JSON, plain KEY a string" {
  emit_event step :n 3 status ok 9>"$OUT"
  [ "$(cat "$OUT")" = '{"event":"step","n":3,"status":"ok"}' ]
}

@test "colors: FORCE_COLOR/CLICOLOR_FORCE force them without a tty, NO_COLOR wins" {
  run env -u NO_COLOR FORCE_COLOR=1 bash -c 'source "$1"; printf %s "$C_RED"' _ "$BATS_TEST_DIRNAME/../../declaroid"
  [ "$output" = $'\e[31m' ]
  run env -u NO_COLOR CLICOLOR_FORCE=1 bash -c 'source "$1"; printf %s "$C_RED"' _ "$BATS_TEST_DIRNAME/../../declaroid"
  [ "$output" = $'\e[31m' ]
  run env FORCE_COLOR=1 NO_COLOR=1 bash -c 'source "$1"; printf %s "$C_RED"' _ "$BATS_TEST_DIRNAME/../../declaroid"
  [ -z "$output" ]
  run env -u NO_COLOR -u CLICOLOR_FORCE FORCE_COLOR=0 bash -c 'source "$1"; printf %s "$C_RED"' _ "$BATS_TEST_DIRNAME/../../declaroid"
  [ -z "$output" ]
}

@test "for_each_app: step events running -> ok/error per app" {
  # shellcheck disable=SC2329
  fake_app() { [[ "$CURRENT_PKG" != com.example.pending ]]; }
  for_each_app "$(fixture build_plans/mixed.yaml)" fake_app 9>"$OUT" 2>/dev/null || true

  run jq -r 'select(.event == "step" and .package == "com.example.pending") | .status' "$OUT"
  [ "${lines[0]}" = "running" ]
  [ "${lines[1]}" = "error" ]
  run jq -r 'select(.event == "step" and .package == "com.example.installed") | .status' "$OUT"
  [ "${lines[1]}" = "ok" ]
  run jq -r 'select(.event == "step") | .phase' "$OUT"
  [ "${lines[0]}" = "fake" ]
}
