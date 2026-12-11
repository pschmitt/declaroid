#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
}

# An index jar (a plain zip is enough to read) with per-ABI builds of
# com.example.split (arm64 is newer than x86_64 is newer than armv7) and one
# build without native code of com.example.plain.
make_index() {
  local dir="$BATS_TEST_TMPDIR/idx"
  mkdir -p "$dir"
  cat > "$dir/index-v1.json" << 'EOF'
{
  "repo": {"address": "https://example.org/repo"},
  "apps": [
    {"packageName": "com.example.split", "suggestedVersionCode": "390"},
    {"packageName": "com.example.plain", "suggestedVersionCode": "5"}
  ],
  "packages": {
    "com.example.split": [
      {"versionCode": 390, "apkName": "split_390.apk", "hash": "h390", "hashType": "sha256", "nativecode": ["x86_64"]},
      {"versionCode": 381, "apkName": "split_381.apk", "hash": "h381", "hashType": "sha256", "nativecode": ["arm64-v8a"]},
      {"versionCode": 342, "apkName": "split_342.apk", "hash": "h342", "hashType": "sha256", "nativecode": ["armeabi-v7a"]},
      {"versionCode": 400, "apkName": "split_400.apk", "hash": "h400", "hashType": "sha256", "nativecode": ["arm64-v8a"]}
    ],
    "com.example.plain": [
      {"versionCode": 5, "apkName": "plain_5.apk", "hash": "h5", "hashType": "sha256"}
    ]
  }
}
EOF
  (cd "$dir" && python3 -I -c 'import zipfile; zipfile.ZipFile("idx.jar", "w").write("index-v1.json")')
  # shellcheck disable=SC2329
  fdroid_index_jars() { printf '%s\n' "$BATS_TEST_TMPDIR/idx/idx.jar"; }
}

@test "fdroid_pick_apk: picks the build for the ABI, not the newest one" {
  make_index
  run fdroid_pick_apk com.example.split "" arm64-v8a
  # 400 is above the suggested 390: the newest arm64 build at or below it
  [ "$output" = "$(printf 'https://example.org/repo\tsplit_381.apk\th381\tsha256\t381')" ]

  run fdroid_pick_apk com.example.split "" x86_64
  [[ "$output" == *split_390.apk* ]]

  run fdroid_pick_apk com.example.split "" "armeabi-v7a,arm64-v8a"
  [[ "$output" == *split_381.apk* ]]
}

@test "fdroid_pick_apk: no ABI is an error for per-ABI builds, not for a plain app" {
  make_index
  run fdroid_pick_apk com.example.split "" ""
  [ "$output" = "NEEDABI x86_64" ]

  run fdroid_pick_apk com.example.plain "" ""
  [[ "$output" == *plain_5.apk* ]]
  run fdroid_pick_apk com.example.plain "" arm64-v8a
  [[ "$output" == *plain_5.apk* ]]
}

@test "fdroid_pick_apk: no build for the ABI, unknown app" {
  make_index
  run fdroid_pick_apk com.example.split "" riscv64
  [ "$output" = NONE ]
  run fdroid_pick_apk com.example.unknown "" arm64-v8a
  [ -z "$output" ]
}

@test "fetch_fdroid_apk: fails loudly without an ABI for per-ABI builds" {
  make_index
  run fetch_fdroid_apk com.example.split "" "" ""
  [ "$status" -eq 1 ]
  [[ "$output" == *"set the top-level abi:"* ]]
}

@test "fetch_fdroid_apk: downloads the picked build and checks its hash" {
  make_index
  local good
  good="$(printf 'apk' | sha256sum | cut -d' ' -f1)"
  sed -i "s/h381/$good/" "$BATS_TEST_TMPDIR/idx/index-v1.json"
  (cd "$BATS_TEST_TMPDIR/idx" && python3 -I -c 'import zipfile; zipfile.ZipFile("idx.jar", "w").write("index-v1.json")')
  # shellcheck disable=SC2329
  curl() {
    local out="" prev="" a
    for a in "$@"
    do
      [[ "$prev" == --output ]] && out="$a"
      prev="$a"
    done
    printf '%s\n' "$*" >> "$BATS_TEST_TMPDIR/curl"
    printf 'apk' > "$out"
  }
  run fetch_fdroid_apk com.example.split "" "" arm64-v8a
  [ "$status" -eq 0 ]
  local path url
  IFS=$'\t' read -r path url <<< "${lines[-1]}"
  [ "$url" = https://example.org/repo/split_381.apk ]
  [ "$(cat "$path")" = apk ]
  grep -q 'repo/split_381.apk' "$BATS_TEST_TMPDIR/curl"

  # a wrong hash is refused and leaves no file
  rm "$path"
  sed -i "s/$good/0000/" "$BATS_TEST_TMPDIR/idx/index-v1.json"
  (cd "$BATS_TEST_TMPDIR/idx" && python3 -I -c 'import zipfile; zipfile.ZipFile("idx.jar", "w").write("index-v1.json")')
  run fetch_fdroid_apk com.example.split "" "" arm64-v8a
  [ "$status" -eq 1 ]
  [ ! -e "$path" ]
}

@test "set_config_abi: string, list, none, invalid; sets the Play architecture" {
  local cfg="$BATS_TEST_TMPDIR/c.yaml"
  printf 'abi: arm64-v8a\n' > "$cfg"
  set_config_abi "$cfg"
  [ "$CONFIG_ABI" = arm64-v8a ]
  [ "$GPLAY_LOCK_ARCH" = arm64 ]

  printf 'abi: [armeabi-v7a, arm64-v8a]\n' > "$cfg"
  set_config_abi "$cfg"
  [ "$CONFIG_ABI" = "armeabi-v7a,arm64-v8a" ]
  [ "$GPLAY_LOCK_ARCH" = armv7 ]

  printf 'store: gplay\n' > "$cfg"
  set_config_abi "$cfg"
  [ -z "$CONFIG_ABI" ]
  [ "$GPLAY_LOCK_ARCH" = arm64 ]

  printf 'abi: "arm_64!"\n' > "$cfg"
  run set_config_abi "$cfg"
  [ "$status" -eq 2 ]
}

@test "current_abis: the app's abi wins over the config's" {
  CONFIG_ABI=arm64-v8a
  CURRENT_ABI=""
  [ "$(current_abis)" = arm64-v8a ]
  # shellcheck disable=SC2034 # read by current_abis
  CURRENT_ABI=x86_64
  [ "$(current_abis)" = x86_64 ]
}
