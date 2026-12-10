#!/usr/bin/env bats

load helpers/load_declaroid

# A gplay-cli stand-in on the PATH (the login runs it through a pty helper,
# so a shell function would not do). `auth login -e EMAIL` prompts for the
# token like the real one, on the terminal; the token "aas_et/good" gives an
# account session, anything else fails. `info` fails with a session whose
# auth_token is "revoked".
setup() {
  load_declaroid
  BIN="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$BIN"
  CALLS="$BATS_TEST_TMPDIR/calls"
  : > "$CALLS"
  # (no /usr/bin/env in the Nix build sandbox)
  printf '#!%s\n' "$BASH" > "$BIN/gplay-cli"
  cat >> "$BIN/gplay-cli" <<'FAKE'
printf '%s\n' "$*" >> "$CALLS"
case "$1 $2" in
  "auth login")
    printf 'Paste Google Auth / OAuth Token:'
    read -r token
    if [[ "$token" == aas_et/good ]]
    then
      mkdir -p "$HOME/.config/gplay-cli"
      printf '{"email":"%s","is_custom":true,"auth_token":"fresh","created_at":1}\n' "$4" > "$HOME/.config/gplay-cli/session.json"
      echo "logged in"
    else
      echo "rejected $token"
      exit 1
    fi
    ;;
  info*)
    [[ "$(jq -r .auth_token "$HOME/.config/gplay-cli/session.json")" != revoked ]] || exit 1
    echo "Latest Version: 10.0 (versionCode: 85124331)"
    ;;
esac
FAKE
  chmod +x "$BIN/gplay-cli"
  export CALLS
  export DECLAROID_SCRIPT_PATH="${DECLAROID_SCRIPT:-$BATS_TEST_DIRNAME/../../declaroid}"
  export HOMEFILE="$BATS_TEST_TMPDIR/homefile"
  PATH="$BIN:$PATH"
  TOKEN_FILE="$BATS_TEST_TMPDIR/token"
  printf 'aas_et/good\n' > "$TOKEN_FILE"
  chmod 600 "$TOKEN_FILE"
  export DECLAROID_GPLAY_AAS_TOKEN_FILE="$TOKEN_FILE" DECLAROID_GPLAY_EMAIL=me@example.org
  python3 -c 'import pty; pty.openpty()' 2> /dev/null || skip "no pty"
}

# shellcheck disable=SC2329 # used by the tests
not_called() { ! grep -q -- "$1" "$CALLS"; }

@test "backend: gplay-cli once an account is configured, else gplaydl" {
  set_gplay_backend
  [ "$(gplay_backend)" = gplay-cli ]
  unset DECLAROID_GPLAY_AAS_TOKEN_FILE
  set_gplay_backend
  [ "$(gplay_backend)" = gplaydl ]
  export DECLAROID_GPLAY_CLI_SESSION=/x
  set_gplay_backend
  [ "$(gplay_backend)" = gplay-cli ]
  # an explicit choice wins
  export DECLAROID_GPLAY_BACKEND=gplaydl
  set_gplay_backend
  [ "$(gplay_backend)" = gplaydl ]
}

@test "gplay_cli_login: feeds the token to the prompt, never through the arguments" {
  home="$BATS_TEST_TMPDIR/home"
  mkdir "$home"
  run gplay_cli_login "$home"
  [ "$status" -eq 0 ]
  [ "$(jq -r .email "$home/.config/gplay-cli/session.json")" = me@example.org ]
  grep -qx 'auth login -e me@example.org' "$CALLS"
  not_called aas_et
  [[ "$output" != *aas_et* ]]
  [ -e "$home/.logged-in" ]
}

@test "gplay_cli_login: a rejected token fails and is not shown" {
  printf 'aas_et/bad\n' > "$TOKEN_FILE"
  home="$BATS_TEST_TMPDIR/home"
  mkdir "$home"
  run gplay_cli_login "$home"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not sign in"* ]]
  [[ "$output" != *aas_et/bad* ]]
}

@test "gplay_cli_login: needs the email and a readable token file" {
  DECLAROID_GPLAY_EMAIL="" run gplay_cli_login "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  [[ "$output" == *DECLAROID_GPLAY_EMAIL* ]]
  DECLAROID_GPLAY_AAS_TOKEN_FILE="$BATS_TEST_TMPDIR/missing" run gplay_cli_login "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Cannot read"* ]]
}

@test "gplay_cli_run: with a token file only, it logs in and then runs gplay-cli in that HOME" {
  run gplay_cli_run info com.example.app
  [ "$status" -eq 0 ]
  [[ "$output" == *"versionCode: 85124331"* ]]
  grep -qx 'auth login -e me@example.org' "$CALLS"
  grep -qx 'info com.example.app' "$CALLS"
}

@test "gplay_session_prepare: makes a private HOME (removed by the exit trap)" {
  # in a subshell: it sets the EXIT trap
  run bash -c 'source "$DECLAROID_SCRIPT_PATH"; gplay_session_prepare; [[ -d "$GPLAY_CLI_HOME" ]] && stat -c %a "$GPLAY_CLI_HOME"; printf "%s\n" "$GPLAY_CLI_HOME" > "$HOMEFILE"'
  [ "$status" -eq 0 ]
  [ "$output" = 700 ]
  # gone with the process
  [ ! -e "$(cat "$HOMEFILE")" ]
}

@test "gplay_cli_run: one login for a prepared session HOME, shared by later calls" {
  # shellcheck disable=SC2034 # read by gplay_cli_run
  GPLAY_CLI_HOME="$(mktemp -d "$BATS_TEST_TMPDIR/home.XXXXXX")"
  gplay_cli_run info a > /dev/null
  gplay_cli_run info b > /dev/null
  [ "$(grep -c '^auth login' "$CALLS")" -eq 1 ]
  [ "$(grep -c '^info' "$CALLS")" -eq 2 ]
}

@test "gplay_cli_run: a rejected session file is replaced by a login, once" {
  session="$BATS_TEST_TMPDIR/session.json"
  printf '{"email":"me@example.org","auth_token":"revoked","is_custom":true,"created_at":1}\n' > "$session"
  DECLAROID_GPLAY_CLI_SESSION="$session" run gplay_cli_run info com.example.app
  [ "$status" -eq 0 ]
  [[ "$output" == *"signing in again"* ]]
  [ "$(grep -c '^auth login' "$CALLS")" -eq 1 ]
  # the caller's file is untouched
  [ "$(jq -r .auth_token "$session")" = revoked ]
}

@test "gplay_cli_run: a good session file needs no login" {
  session="$BATS_TEST_TMPDIR/session.json"
  printf '{"email":"me@example.org","auth_token":"ok","is_custom":true,"created_at":1}\n' > "$session"
  DECLAROID_GPLAY_CLI_SESSION="$session" run gplay_cli_run info com.example.app
  [ "$status" -eq 0 ]
  not_called '^auth login'
}

@test "gplay_session_prepare: a token file needs the email" {
  DECLAROID_GPLAY_EMAIL="" run gplay_session_prepare
  [ "$status" -eq 1 ]
  [[ "$output" == *DECLAROID_GPLAY_EMAIL* ]]
}
