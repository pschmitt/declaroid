#!/usr/bin/env bats
# shellcheck disable=SC2329 # functions invoked by the sourced script

# A run whose phases need no APKs must not resolve the bundle or update any
# repo index; one that installs builds only what it installs.

load helpers/load_declaroid

setup() {
  load_declaroid
  CALLS="$BATS_TEST_TMPDIR/calls"
  : > "$CALLS"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  local tool
  for tool in nix fdroidcl; do
    printf '#!/usr/bin/env bash\necho "%s $*" >> "%s"\nexit 1\n' "$tool" "$CALLS" > "$BATS_TEST_TMPDIR/bin/$tool"
    chmod +x "$BATS_TEST_TMPDIR/bin/$tool"
  done
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export DECLAROID_BUNDLE='path:/cfg#android-apks'
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"

  CONFIG="$BATS_TEST_TMPDIR/dev.yaml"
  cat > "$CONFIG" <<'YAML'
device: fake
store: fdroid
apps:
  - name: Wanted
    pkg: com.example.wanted
  - name: Gone
    pkg: com.example.gone
    state:
      installed: false
YAML

  resolve_devices() { printf 'fake\n'; }
  adb() {
    case "$3" in
      shell)
        if [[ "$*" == *"pm list packages"* ]]
        then
          printf 'package:com.example.gone\n'
        fi
        ;;
      uninstall) echo "adb $*" >> "$CALLS" ;;
    esac
    return 0
  }
  check_gplay_deps() { return 0; }
}

@test "apply --only remove: no bundle, no index, only the removal" {
  run cmd_apply -c "$CONFIG" -d fake --yes --only remove
  [ "$status" -eq 0 ]
  [ "$(grep -c '^nix ' "$CALLS")" -eq 0 ]
  [ "$(grep -c '^fdroidcl ' "$CALLS")" -eq 0 ]
  grep -q 'uninstall com.example.gone' "$CALLS"
}

@test "apply --only enforce: no bundle, no index" {
  run cmd_apply -c "$CONFIG" -d fake --yes --only enforce --enforce-only com.example.other
  [ "$(grep -c '^nix ' "$CALLS")" -eq 0 ]
  [ "$(grep -c '^fdroidcl ' "$CALLS")" -eq 0 ]
}

@test "apply --only modules,grants: no bundle, no index" {
  run cmd_apply -c "$CONFIG" -d fake --yes --only modules,grants
  [ "$(grep -c '^nix ' "$CALLS")" -eq 0 ]
  [ "$(grep -c '^fdroidcl ' "$CALLS")" -eq 0 ]
}

@test "apply with nothing to install: no bundle, no index" {
  adb() {
    if [[ "$3" == shell && "$*" == *"pm list packages"* ]]
    then
      printf 'package:com.example.wanted\n'
    fi
    return 0
  }
  run cmd_apply -c "$CONFIG" -d fake --yes --no-enforce
  [ "$(grep -c '^nix ' "$CALLS")" -eq 0 ]
  [ "$(grep -c '^fdroidcl ' "$CALLS")" -eq 0 ]
}

@test "apply --only install: the bundle is asked for exactly the pending package" {
  run cmd_apply -c "$CONFIG" -d fake --yes --only install
  grep -q '^nix eval --json path:/cfg#android-apks.byPackage' "$CALLS"
  # the bundle failed (the fake nix fails): one warning, then the store: the
  # F-Droid index of that app is updated -- the only index touched
  [[ "$output" == *"bundle: cannot read the per-package outputs"* ]]
  grep -q '^fdroidcl update' "$CALLS"
}

@test "a failed index update uses the cached index with a warning" {
  fake_jar="$BATS_TEST_TMPDIR/xdg/fdroidcl/f-droid.jar"
  mkdir -p "$(dirname "$fake_jar")"
  printf 'x' > "$fake_jar"
  fdroid_index_jars() { printf '%s\n' "$fake_jar"; }
  # shellcheck disable=SC2034 # read by fdroid_index_update_or_cached
  FDROID_REPO_URL=""
  run fdroid_index_update_or_cached false
  [ "$status" -eq 0 ]
  [[ "$output" == *"using the cached one"* ]]

  rm "$fake_jar"
  run fdroid_index_update_or_cached false
  [ "$status" -eq 1 ]
}
