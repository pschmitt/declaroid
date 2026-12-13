#!/usr/bin/env bats

load helpers/load_declaroid

setup() {
  load_declaroid
}

# A signed F-Droid index jar (index-v1.jar) made with a throwaway key.
# make_jar DIR NAME [index|sf]: DIR/NAME.jar, tampered with after signing
# when asked; sets FPR.
make_jar() {
  local dir="$1" name="$2" tamper="${3:-}" w="$1/$2.work"
  mkdir -p "$w/META-INF"
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "$w/key.pem" -out "$w/cert.pem" -subj /CN=test -days 2 2> /dev/null
  FPR="$(openssl x509 -in "$w/cert.pem" -outform DER | sha256sum | cut -d' ' -f1)"
  printf '{"repo":{},"apps":[],"packages":{}}' > "$w/index-v1.json"
  local idx_digest
  idx_digest="$(openssl dgst -sha256 -binary "$w/index-v1.json" | base64 | tr -d '\n')"
  printf 'Manifest-Version: 1.0\r\n\r\nName: index-v1.json\r\nSHA-256-Digest: %s\r\n\r\n' "$idx_digest" > "$w/META-INF/MANIFEST.MF"
  printf 'Signature-Version: 1.0\r\nSHA-256-Digest-Manifest: %s\r\n\r\n' \
    "$(openssl dgst -sha256 -binary "$w/META-INF/MANIFEST.MF" | base64 | tr -d '\n')" > "$w/META-INF/T.SF"
  openssl smime -sign -binary -noattr -outform DER -signer "$w/cert.pem" -inkey "$w/key.pem" \
    -in "$w/META-INF/T.SF" -out "$w/META-INF/T.RSA"
  [[ "$tamper" != index ]] || printf '{"repo":{},"apps":[{}],"packages":{}}' > "$w/index-v1.json"
  [[ "$tamper" != sf ]] || sed -i 's/^Signature-Version: 1.0/Signature-Version: 1.1/' "$w/META-INF/T.SF"
  python3 -I - "$w" "$dir/$name.jar" << 'PY'
import sys, zipfile
w, out = sys.argv[1:]
with zipfile.ZipFile(out, "w") as z:
    for n in ("META-INF/MANIFEST.MF", "META-INF/T.SF", "META-INF/T.RSA", "index-v1.json"):
        z.write(f"{w}/{n}", n)
PY
}

@test "verify_fdroid_index_jar: accepts the pinned fingerprint, in any notation" {
  make_jar "$BATS_TEST_TMPDIR" good
  run verify_fdroid_index_jar "$BATS_TEST_TMPDIR/good.jar" "$FPR"
  [ "$status" -eq 0 ]
  run verify_fdroid_index_jar "$BATS_TEST_TMPDIR/good.jar" "$(sed 's/../&:/g;s/:$//' <<< "${FPR^^}")"
  [ "$status" -eq 0 ]
}

@test "verify_fdroid_index_jar: refuses another fingerprint" {
  make_jar "$BATS_TEST_TMPDIR" good
  run verify_fdroid_index_jar "$BATS_TEST_TMPDIR/good.jar" "$(printf '0%.0s' {1..64})"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not by the pinned"* ]]
}

@test "verify_fdroid_index_jar: refuses a changed index" {
  make_jar "$BATS_TEST_TMPDIR" bad index
  run verify_fdroid_index_jar "$BATS_TEST_TMPDIR/bad.jar" "$FPR"
  [ "$status" -eq 1 ]
  [[ "$output" == *"does not match its signed digest"* ]]
}

@test "verify_fdroid_index_jar: refuses a changed signature file" {
  make_jar "$BATS_TEST_TMPDIR" bad sf
  run verify_fdroid_index_jar "$BATS_TEST_TMPDIR/bad.jar" "$FPR"
  [ "$status" -eq 1 ]
  [[ "$output" == *"signature of the index is invalid"* ]]
}

@test "fdroid_repo_verify: deletes an index that fails" {
  local url=https://example.org/repo dir slug
  dir="$(fdroid_repo_dir "$url")"
  slug="$(fdroid_repo_slug "$url")"
  mkdir -p "$dir/config/fdroidcl"
  make_jar "$dir/config/fdroidcl" "$slug"
  run fdroid_repo_verify "$url" "$(printf '0%.0s' {1..64})"
  [ "$status" -eq 1 ]
  [ ! -e "$dir/config/fdroidcl/$slug.jar" ]
  # nothing to check without a pin
  run fdroid_repo_verify "$url" ""
  [ "$status" -eq 0 ]
}

@test "fdroid_repo_slug: IzzyOnDroid keeps its name, others are keyed by URL" {
  [ "$(fdroid_repo_slug "$IZZYONDROID_REPO_URL")" = izzyondroid ]
  [ "$(fdroid_repo_slug "$IZZYONDROID_REPO_URL/")" = izzyondroid ]
  local a
  a="$(fdroid_repo_slug https://app.futo.org/fdroid/repo)"
  [[ "$a" == app.futo.org-???????? ]]
  [ "$a" = "$(fdroid_repo_slug https://app.futo.org/fdroid/repo/)" ]
  [ "$a" != "$(fdroid_repo_slug https://app.futo.org/other/repo)" ]
  [ "$(fdroid_repo_dir https://app.futo.org/fdroid/repo)" = "$CACHE_ROOT/fdroidcl-$a" ]
}

@test "fdroid_resolve_repo: main repo, izzyondroid, third-party repo" {
  fdroid_resolve_repo fdroid "" ""
  [ -z "$FDROID_REPO_URL" ]

  fdroid_resolve_repo izzyondroid "" ""
  [ "$FDROID_REPO_URL" = "$IZZYONDROID_REPO_URL" ]
  [ "$FDROID_REPO_FPR" = "$IZZYONDROID_REPO_FPR" ]

  fdroid_resolve_repo fdroid "https://example.org/repo/" "AB:CD:$(printf 'ef%.0s' {1..30})"
  [ "$FDROID_REPO_URL" = https://example.org/repo ]
  [ "$FDROID_REPO_FPR" = "abcd$(printf 'ef%.0s' {1..30})" ]

  # IzzyOnDroid as a fdroid_repo is still pinned
  fdroid_resolve_repo fdroid "$IZZYONDROID_REPO_URL" ""
  [ "$FDROID_REPO_FPR" = "$IZZYONDROID_REPO_FPR" ]
}

@test "fdroid_resolve_repo: refuses a URL without http(s) and a bad fingerprint" {
  run fdroid_resolve_repo fdroid "!invalid" ""
  [ "$status" -eq 1 ]
  run fdroid_resolve_repo fdroid "https://example.org/repo" "abc"
  [ "$status" -eq 1 ]
}

@test "config_fdroid_repos: one row per distinct repo" {
  run config_fdroid_repos "$(fixture config_stores/fdroid_repos.yaml)"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  printf '%s\n' "${lines[@]}" | grep -qx "fdroid${ROW_SEP}${ROW_SEP}"
  printf '%s\n' "${lines[@]}" | grep -qx "fdroid${ROW_SEP}https://example.org/repo${ROW_SEP}AB:CD"
  printf '%s\n' "${lines[@]}" | grep -qx "izzyondroid${ROW_SEP}${ROW_SEP}"
}

@test "ensure_fdroid_repo: sets up an isolated config once and verifies the index" {
  local url=https://example.org/repo
  # shellcheck disable=SC2329
  fdroidcl() {
    printf '%s|%s|%s\n' "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$*" >> "$BATS_TEST_TMPDIR/calls"
    case "$1" in
      repo)
        if [[ "${2:-}" == add ]]
        then
          mkdir -p "$XDG_CONFIG_HOME/fdroidcl"
          printf 'Name: %s\n' "$3" > "$XDG_CONFIG_HOME/fdroidcl/repos"
        elif [[ -z "${2:-}" ]]
        then
          cat "$XDG_CONFIG_HOME/fdroidcl/repos" 2> /dev/null || true
        fi
        ;;
      update)
        cp "$BATS_TEST_TMPDIR/index.jar" "$XDG_CONFIG_HOME/fdroidcl/$(fdroid_repo_slug "$url").jar"
        ;;
    esac
  }
  make_jar "$BATS_TEST_TMPDIR" index

  run ensure_fdroid_repo "$url" "$FPR"
  [ "$status" -eq 0 ]
  local dir
  dir="$(fdroid_repo_dir "$url")"
  grep -q "^$dir/config|$dir/cache|repo remove f-droid$" "$BATS_TEST_TMPDIR/calls"
  grep -q "repo add $(fdroid_repo_slug "$url") $url$" "$BATS_TEST_TMPDIR/calls"
  grep -q '|update$' "$BATS_TEST_TMPDIR/calls"

  # registered: no second setup
  : > "$BATS_TEST_TMPDIR/calls"
  ensure_fdroid_repo "$url" "$FPR" 2> /dev/null
  if grep -q 'repo add\|update' "$BATS_TEST_TMPDIR/calls"
  then
    return 1
  fi

  # a wrong pin refuses it
  # shellcheck disable=SC2034 # read by ensure_fdroid_repo
  FDROID_INDEX_VERIFIED=()
  run ensure_fdroid_repo "$url" "$(printf '0%.0s' {1..64})"
  [ "$status" -eq 1 ]
}
