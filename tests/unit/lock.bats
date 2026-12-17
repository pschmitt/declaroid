#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid

  # Stand-ins for the network (defined after load_declaroid, see
  # module_state.bats).
  # shellcheck disable=SC2329
  github_release_asset() {
    case "$CURRENT_REPO" in
      o/gh)
        printf 'gh.apk\thttps://github.com/o/gh/releases/download/v1/gh.apk\tsha256:%s\tv1\n' "$(printf 'b%.0s' {1..64})"
        ;;
      o/old)
        printf 'old.apk\thttps://github.com/o/old/releases/download/v2/old.apk\t\tv2\n'
        ;;
      *)
        return 1
        ;;
    esac
  }
  # shellcheck disable=SC2329
  sha256_of_url() {
    printf '%s\n' "$(printf 'c%.0s' {1..64})"
  }

  # shellcheck disable=SC2329
  gplay_current_version_code() { printf '%s\n' "${FAKE_VC:-85022643}"; }
  # shellcheck disable=SC2329
  gplay_nar_hash() { printf '%s %s\n' "$1" "$2" >> "$BATS_TEST_TMPDIR/hashed"; printf 'sha256-%s=\n' "$(printf 'e%.0s' {1..43})"; }

  # Adding the APKs to the Nix store (tested in fetch_flat.bats).
  # shellcheck disable=SC2329
  lock_cache_apk() { printf '%s %s\n' "$1" "$2" >> "$BATS_TEST_TMPDIR/cached"; }

  # The backend binary check of cmd_lock (command -v finds functions).
  # shellcheck disable=SC2329
  gplaydl() { :; }
  # shellcheck disable=SC2329
  gplay-cli() { :; }

  CONFIG="$BATS_TEST_TMPDIR/devices/phone.yaml"
  mkdir -p "$(dirname "$CONFIG")"
  # fixtures are read-only in the Nix sandbox; tests overwrite this copy
  cat "$(fixture lock.yaml)" > "$CONFIG"
}

@test "lock_file_for: the config's path with .lock.json" {
  run lock_file_for android/mp4.yaml
  [ "$output" = "android/mp4.lock.json" ]
  run lock_file_for dir/x.yml
  [ "$output" = "dir/x.lock.json" ]
}

@test "lock_file_for: the config's lock_file: wins" {
  printf 'lock_file: ~/checkout/phone.lock.json\n' > "$BATS_TEST_TMPDIR/gen.yaml"
  HOME=/home/me run lock_file_for "$BATS_TEST_TMPDIR/gen.yaml"
  [ "$status" -eq 0 ]
  [ "$output" = "/home/me/checkout/phone.lock.json" ]
}

@test "lock_file_for: a relative lock_file: is relative to the config" {
  printf 'lock_file: android/phone.lock.json\n' > "$BATS_TEST_TMPDIR/gen.yaml"
  run lock_file_for "$BATS_TEST_TMPDIR/gen.yaml"
  [ "$status" -eq 0 ]
  [ "$output" = "$BATS_TEST_TMPDIR/android/phone.lock.json" ]
}

@test "lock: pins github/url apps and gplay apps, skips unwanted apps" {
  run cmd_lock -c "$CONFIG"
  # com.example.broken cannot be resolved
  [ "$status" -eq 1 ]
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  [ "$(jq -r '.version' "$lock")" = 1 ]
  [ "$(jq -r '.apps | keys | join(" ")' "$lock")" = "com.example.gh com.example.olddigest com.example.play com.example.url" ]
  [ "$(jq -c '.apps["com.example.play"]' "$lock")" = "{\"arch\":\"arm64\",\"hash\":\"sha256-$(printf 'e%.0s' {1..43})=\",\"store\":\"gplay\",\"versionCode\":85022643}" ]
  [ "$(jq -r '.apps["com.example.gh"].sha256' "$lock")" = "$(printf 'b%.0s' {1..64})" ]
  [ "$(jq -r '.apps["com.example.gh"].version' "$lock")" = v1 ]
  # no digest from GitHub: hashed from the download
  [ "$(jq -r '.apps["com.example.olddigest"].sha256' "$lock")" = "$(printf 'c%.0s' {1..64})" ]
  # the config's own sha256, lowercased
  [ "$(jq -r '.apps["com.example.url"].sha256' "$lock")" = "$(printf 'a%.0s' {1..64})" ]
  [ "$(jq -r '.apps["com.example.url"].url' "$lock")" = "https://example.org/app.apk" ]
}

@test "lock: every pinned URL APK is added to the store" {
  run cmd_lock -c "$CONFIG"
  grep -qx "com.example.gh $(printf 'b%.0s' {1..64})" "$BATS_TEST_TMPDIR/cached"
  grep -qx "com.example.url $(printf 'a%.0s' {1..64})" "$BATS_TEST_TMPDIR/cached"
}

@test "lock: a failed lookup keeps the app's previous entry" {
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  printf '{"version":1,"apps":{"com.example.broken":{"store":"github","url":"https://x/y.apk","sha256":"%s"}}}\n' "$(printf 'd%.0s' {1..64})" > "$lock"
  run cmd_lock -c "$CONFIG"
  [ "$status" -eq 1 ]
  [ "$(jq -r '.apps["com.example.broken"].url' "$lock")" = "https://x/y.apk" ]
}

@test "install_app: installs from the bundle without touching the store" {
  # shellcheck disable=SC2329
  is_installed() { return 1; }
  # shellcheck disable=SC2329
  install_apk_files() { printf '%s\n' "$*" > "$BATS_TEST_TMPDIR/installed"; }
  # shellcheck disable=SC2329
  install_github() { touch "$BATS_TEST_TMPDIR/fetched"; }
  # shellcheck disable=SC2329
  sync_app_disabled_state() { return 0; }
  # shellcheck disable=SC2034 # read by install_app
  local -A INSTALL_ONLY_PKGS=()
  # shellcheck disable=SC2034 # read by install_app
  BUNDLE_DIR="$BATS_TEST_TMPDIR/bundle"
  mkdir -p "$BUNDLE_DIR"
  : > "$BUNDLE_DIR/com.example.gh.apk"
  # shellcheck disable=SC2034
  CURRENT_NAME="GitHub app" CURRENT_PKG=com.example.gh CURRENT_STORE=github CURRENT_STATE_INSTALLED=true DRY_RUN="" VERBOSE="" DEVICE_SERIAL=fake

  install_app > /dev/null 2>&1
  [ "$(cat "$BATS_TEST_TMPDIR/installed")" = " $BUNDLE_DIR/com.example.gh.apk" ]
  [ ! -e "$BATS_TEST_TMPDIR/fetched" ]

  # Not in the bundle: the store as before.
  rm "$BUNDLE_DIR/com.example.gh.apk" "$BATS_TEST_TMPDIR/installed"
  install_app > /dev/null 2>&1
  [ -e "$BATS_TEST_TMPDIR/fetched" ]
  [ ! -e "$BATS_TEST_TMPDIR/installed" ]
}

@test "resolve_bundle_ref: explicit dir, default dir, default installable (unbuilt), none" {
  # shellcheck disable=SC2329
  nix() { touch "$BATS_TEST_TMPDIR/nix_called"; }
  mkdir -p "$BATS_TEST_TMPDIR/explicit"
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"

  run resolve_bundle_ref "$BATS_TEST_TMPDIR/explicit"
  [ "$output" = "$BATS_TEST_TMPDIR/explicit" ]

  # nothing configured: no bundle
  run resolve_bundle_ref ""
  [ "$status" -eq 0 ]
  [ -z "$output" ]

  # the Home Manager module's file: a flake installable, handed on as is
  mkdir -p "$XDG_CONFIG_HOME/declaroid"
  printf 'path:/cfg#android-apks\n' > "$XDG_CONFIG_HOME/declaroid/bundle"
  run resolve_bundle_ref ""
  [ "$output" = "path:/cfg#android-apks" ]
  [ ! -e "$BATS_TEST_TMPDIR/nix_called" ]

  # ... or a directory
  rm "$XDG_CONFIG_HOME/declaroid/bundle"
  ln -s "$BATS_TEST_TMPDIR/explicit" "$XDG_CONFIG_HOME/declaroid/bundle"
  run resolve_bundle_ref ""
  [ "$output" = "$XDG_CONFIG_HOME/declaroid/bundle" ]
}

# A nix that knows two bundle packages and "builds" them by creating the path.
fake_nix() {
  mkdir -p "$BATS_TEST_TMPDIR/bin" "$BATS_TEST_TMPDIR/store"
  cat > "$BATS_TEST_TMPDIR/bin/nix" <<EOS
#!/usr/bin/env bash
echo "\$*" >> "$BATS_TEST_TMPDIR/nix_calls"
case "\$1" in
  eval)
    printf '{"com.example.a":{"link":"com.example.a.apk","path":"$BATS_TEST_TMPDIR/store/a.apk"},"com.example.p":{"link":"com.example.p","path":"$BATS_TEST_TMPDIR/store/p"},"com.example.z":{"link":"com.example.z.apk","path":"$BATS_TEST_TMPDIR/store/z.apk"}}\n'
    ;;
  build)
    if [[ -n "\${FAKE_NIX_FAIL:-}" ]]
    then
      for i in 1 2 3; do echo "error: path '/nix/store/x\$i.apk' is required, but there is no substituter that can build it" >&2; done
      exit 1
    fi
    for arg in "\${@:2}"
    do
      case "\$arg" in
        *com.example.a*) : > "$BATS_TEST_TMPDIR/store/a.apk" ;;
        *com.example.p*) mkdir -p "$BATS_TEST_TMPDIR/store/p" ;;
      esac
    done
    ;;
esac
EOS
  chmod +x "$BATS_TEST_TMPDIR/bin/nix"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "prepare_bundle_packages: builds only the wanted packages and links them" {
  fake_nix
  BUNDLE_DIR=""
  VERBOSE=""
  prepare_bundle_packages 'path:/cfg#android-apks' com.example.a com.example.p com.example.notinbundle 2>/dev/null
  # one eval, one build -- of exactly the two bundled packages asked for
  [ "$(grep -c '^eval ' "$BATS_TEST_TMPDIR/nix_calls")" -eq 1 ]
  [ "$(grep -c '^build ' "$BATS_TEST_TMPDIR/nix_calls")" -eq 1 ]
  grep '^build ' "$BATS_TEST_TMPDIR/nix_calls" | grep -q 'com.example.a'
  grep '^build ' "$BATS_TEST_TMPDIR/nix_calls" | grep -q 'com.example.p'
  [ "$(grep '^build ' "$BATS_TEST_TMPDIR/nix_calls" | grep -c 'com.example.z')" -eq 0 ]
  [ -f "$BUNDLE_DIR/com.example.a.apk" ]
  [ -d "$BUNDLE_DIR/com.example.p" ]
  [ ! -e "$BUNDLE_DIR/com.example.z.apk" ]
}

@test "prepare_bundle_packages: what is already in the store is not built" {
  fake_nix
  mkdir -p "$BATS_TEST_TMPDIR/store"
  : > "$BATS_TEST_TMPDIR/store/a.apk"
  BUNDLE_DIR=""
  VERBOSE=""
  prepare_bundle_packages 'path:/cfg#android-apks' com.example.a 2>/dev/null
  [ "$(grep -c '^build ' "$BATS_TEST_TMPDIR/nix_calls")" -eq 0 ]
  [ -f "$BUNDLE_DIR/com.example.a.apk" ]
}

@test "prepare_bundle_packages: a failing build is one summary line, not nix's per-path errors" {
  fake_nix
  BUNDLE_DIR=""
  VERBOSE=""
  FAKE_NIX_FAIL=1 run prepare_bundle_packages 'path:/cfg#android-apks' com.example.a com.example.p
  [ "$status" -eq 0 ]
  [[ "$output" != *"is required"* ]]
  [[ "$output" == *"bundle: 2 APK(s) not in any cache; using the stores"* ]]
  [ "$(grep -c 'not in any cache' <<< "$output")" -eq 1 ]
}

@test "prepare_bundle_packages: a bundle without per-package outputs is a warning" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\nexit 1\n' > "$BATS_TEST_TMPDIR/bin/nix"
  chmod +x "$BATS_TEST_TMPDIR/bin/nix"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH" run prepare_bundle_packages 'path:/cfg#android-apks' com.example.a
  [ "$status" -eq 0 ]
  [[ "$output" == *"using the stores"* ]]
}

@test "prepare_bundle_packages: a directory or no packages never calls nix" {
  fake_nix
  prepare_bundle_packages "$BATS_TEST_TMPDIR" com.example.a
  prepare_bundle_packages 'path:/cfg#android-apks'
  [ ! -e "$BATS_TEST_TMPDIR/nix_calls" ]
}

@test "lock: a gplay app at an unchanged version code is not downloaded again" {
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  printf '{"version":1,"apps":{"com.example.play":{"store":"gplay","versionCode":85022643,"arch":"arm64","hash":"sha256-old="}}}\n' > "$lock"
  run cmd_lock -c "$CONFIG"
  [ ! -e "$BATS_TEST_TMPDIR/hashed" ]
  [ "$(jq -r '.apps["com.example.play"].hash' "$lock")" = "sha256-old=" ]

  # a new version code: hashed again
  FAKE_VC=85100000 run cmd_lock -c "$CONFIG"
  grep -qx 'com.example.play 85100000' "$BATS_TEST_TMPDIR/hashed"
  [ "$(jq -r '.apps["com.example.play"].versionCode' "$lock")" = 85100000 ]
}

@test "lock: a gplay lookup that fails keeps the previous entry" {
  # shellcheck disable=SC2329
  gplay_current_version_code() { return 1; }
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  printf '{"version":1,"apps":{"com.example.play":{"store":"gplay","versionCode":1,"arch":"arm64","hash":"sha256-old="}}}\n' > "$lock"
  run cmd_lock -c "$CONFIG"
  [ "$status" -eq 1 ]
  [ "$(jq -r '.apps["com.example.play"].versionCode' "$lock")" = 1 ]
}

@test "install_app: a bundled gplay app (a directory) installs its splits" {
  # Only the Play Store is installed (the app itself is not).
  # shellcheck disable=SC2329
  is_installed() { [ "$2" = com.android.vending ] && [ ! -e "$BATS_TEST_TMPDIR/no-play" ]; }
  # shellcheck disable=SC2329
  install_splits() { printf '%s\n' "$*" > "$BATS_TEST_TMPDIR/installed"; }
  # shellcheck disable=SC2329
  install_gplay() { touch "$BATS_TEST_TMPDIR/fetched"; }
  # shellcheck disable=SC2329
  sync_app_disabled_state() { return 0; }
  # shellcheck disable=SC2034 # read by install_app
  local -A INSTALL_ONLY_PKGS=()
  # shellcheck disable=SC2034 # read by install_app
  BUNDLE_DIR="$BATS_TEST_TMPDIR/bundle"
  mkdir -p "$BUNDLE_DIR/com.example.play"
  # shellcheck disable=SC2034
  CURRENT_NAME="Play app" CURRENT_PKG=com.example.play CURRENT_STORE=gplay CURRENT_STATE_INSTALLED=true DRY_RUN="" VERBOSE="" DEVICE_SERIAL=fake

  install_app > /dev/null 2>&1
  [ "$(cat "$BATS_TEST_TMPDIR/installed")" = "com.android.vending $BUNDLE_DIR/com.example.play" ]
  [ ! -e "$BATS_TEST_TMPDIR/fetched" ]

  rm "$BATS_TEST_TMPDIR/installed"
  DRY_RUN=1 run install_app
  [[ "$output" == *"would install com.example.play via the bundle"* ]]

  # A device without the Play Store: no installer attribution.
  touch "$BATS_TEST_TMPDIR/no-play"
  # shellcheck disable=SC2034 # read by play_installer
  PLAY_INSTALLER_CACHE=()
  install_app > /dev/null 2>&1
  [ "$(cat "$BATS_TEST_TMPDIR/installed")" = " $BUNDLE_DIR/com.example.play" ]
}

@test "install_apk_files: splits with an installer go through a pm session" {
  # A fake adb that logs every call and answers like pm.
  # shellcheck disable=SC2329
  adb() {
    printf '%s\n' "$*" >> "$BATS_TEST_TMPDIR/adb"
    case "$*" in
      *"pm install-create"*) echo "Success: created install session [42]" ;;
      *"pm install-write"*) echo "Success: streamed 3 bytes" ;;
      *"pm install-commit"*) echo "Success" ;;
    esac
  }
  # shellcheck disable=SC2329
  effective_target_user() { echo 0; }
  # shellcheck disable=SC2034
  DEVICE_SERIAL=fake GRANT_PERMISSIONS=""
  printf 'a' > "$BATS_TEST_TMPDIR/base.apk"
  printf 'b' > "$BATS_TEST_TMPDIR/split.apk"

  install_apk_files com.android.vending "$BATS_TEST_TMPDIR/base.apk" "$BATS_TEST_TMPDIR/split.apk" 2> /dev/null
  grep -q 'pm install-create -r -i com.android.vending --user 0' "$BATS_TEST_TMPDIR/adb"
  [ "$(grep -c 'pm install-write -S 1 42' "$BATS_TEST_TMPDIR/adb")" -eq 2 ]
  grep -q 'pm install-commit 42' "$BATS_TEST_TMPDIR/adb"
  [ "$(grep -c install-multiple "$BATS_TEST_TMPDIR/adb")" -eq 0 ]
  # the pushed files are removed again
  grep -q 'shell rm -rf /data/local/tmp/declaroid-' "$BATS_TEST_TMPDIR/adb"

  # Without an installer: install-multiple as before.
  : > "$BATS_TEST_TMPDIR/adb"
  install_apk_files "" "$BATS_TEST_TMPDIR/base.apk" "$BATS_TEST_TMPDIR/split.apk" 2> /dev/null
  grep -q 'install-multiple -r --user 0' "$BATS_TEST_TMPDIR/adb"
}

@test "lock: a gplay-cli entry records its backend, from the config key" {
  { printf 'gplay_backend: gplay-cli\n'; cat "$(fixture lock.yaml)"; } > "$CONFIG.new" && mv -f "$CONFIG.new" "$CONFIG"
  run cmd_lock -c "$CONFIG"
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  [ "$(jq -r '.apps["com.example.play"].backend' "$lock")" = gplay-cli ]
  # a github entry is not touched
  [ "$(jq -r '.apps["com.example.gh"].backend // "none"' "$lock")" = none ]
}

@test "lock: DECLAROID_GPLAY_BACKEND wins over the config key" {
  { printf 'gplay_backend: gplay-cli\n'; cat "$(fixture lock.yaml)"; } > "$CONFIG.new" && mv -f "$CONFIG.new" "$CONFIG"
  DECLAROID_GPLAY_BACKEND=gplaydl run cmd_lock -c "$CONFIG"
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  [ "$(jq -r '.apps["com.example.play"] | has("backend")' "$lock")" = false ]
}

@test "lock: a gplaydl entry is not reused for gplay-cli, and the hash is cached per backend" {
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  old="sha256-$(printf 'f%.0s' {1..43})="
  printf '{"version":1,"apps":{"com.example.play":{"store":"gplay","versionCode":85022643,"arch":"arm64","hash":"%s"}}}\n' "$old" > "$lock"
  # unchanged version code and backend: no download
  run cmd_lock -c "$CONFIG"
  [ ! -e "$BATS_TEST_TMPDIR/hashed" ]
  [ "$(jq -r '.apps["com.example.play"].hash' "$lock")" = "$old" ]
  # another backend: downloaded again, hash cached apart from gplaydl's
  DECLAROID_GPLAY_BACKEND=gplay-cli run cmd_lock -c "$CONFIG"
  [ "$(cat "$BATS_TEST_TMPDIR/hashed")" = "com.example.play 85022643" ]
  [ "$(jq -r '.apps["com.example.play"].hash' "$lock")" != "$old" ]
  [ -f "$CACHE_ROOT/com.example.play/.lock-hash-gplay-cli-85022643-arm64" ]
}

@test "lock: a fdroid app of a third-party repo is pinned to that repo's URL" {
  # shellcheck disable=SC2329
  fdroid_refresh_index() { :; }
  # shellcheck disable=SC2329
  fetch_fdroid_apk() {
    printf 'fetch %s %s %s [%s]\n' "$1" "$2" "$3" "$4" >> "$BATS_TEST_TMPDIR/refreshed"
    printf 'keyboard' > "$BATS_TEST_TMPDIR/keyboard-1.apk"
    printf '%s\thttps://example.org/fdroid/repo/keyboard-1.apk\n' "$BATS_TEST_TMPDIR/keyboard-1.apk"
  }
  cat > "$CONFIG" << 'EOF'
apps:
  - name: Keyboard
    pkg: org.example.kb
    store: fdroid
    fdroid_repo:
      url: https://example.org/fdroid/repo/
      fingerprint: "AB:CD:EF"
    abi: arm64-v8a
EOF
  run cmd_lock -c "$CONFIG"
  # not a SHA-256
  [ "$status" -eq 1 ]

  sed -i "s/AB:CD:EF/$(printf 'ab%.0s' {1..32})/" "$CONFIG"
  run cmd_lock -c "$CONFIG"
  [ "$status" -eq 0 ]
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  [ "$(jq -r '.apps["org.example.kb"].store' "$lock")" = fdroid ]
  [ "$(jq -r '.apps["org.example.kb"].url' "$lock")" = https://example.org/fdroid/repo/keyboard-1.apk ]
  [ "$(jq -r '.apps["org.example.kb"].sha256' "$lock")" = "$(printf keyboard | sha256sum | cut -d' ' -f1)" ]
  grep -qxF "fetch org.example.kb https://example.org/fdroid/repo $(printf 'ab%.0s' {1..32}) [arm64-v8a]" "$BATS_TEST_TMPDIR/refreshed"
}

@test "lock: izzyondroid and plain fdroid keep their repos" {
  # shellcheck disable=SC2329
  fdroid_refresh_index() { :; }
  # shellcheck disable=SC2329
  fetch_fdroid_apk() {
    printf 'fetch %s [%s] [%s]\n' "$1" "$2" "$4" >> "$BATS_TEST_TMPDIR/refreshed"
    printf 'x' > "$BATS_TEST_TMPDIR/$1.apk"
    case "$2" in
      "") printf '%s\thttps://f-droid.org/repo/%s.apk\n' "$BATS_TEST_TMPDIR/$1.apk" "$1" ;;
      *) printf '%s\t%s/%s.apk\n' "$BATS_TEST_TMPDIR/$1.apk" "$2" "$1" ;;
    esac
  }
  cat > "$CONFIG" << 'EOF'
apps:
  - {name: Izzy, pkg: a.izzy, store: izzyondroid}
  - {name: Main, pkg: a.main, store: fdroid, abi: x86_64}
EOF
  run cmd_lock -c "$CONFIG"
  [ "$status" -eq 0 ]
  lock="$BATS_TEST_TMPDIR/devices/phone.lock.json"
  [ "$(jq -r '.apps["a.izzy"].url' "$lock")" = https://apt.izzysoft.de/fdroid/repo/a.izzy.apk ]
  [ "$(jq -r '.apps["a.izzy"].store' "$lock")" = izzyondroid ]
  [ "$(jq -r '.apps["a.main"].url' "$lock")" = https://f-droid.org/repo/a.main.apk ]
  grep -qxF 'fetch a.main [] [x86_64]' "$BATS_TEST_TMPDIR/refreshed"
}
