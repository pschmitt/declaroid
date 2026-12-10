# Development

The whole tool is the `declaroid` bash script at the repo root, plus a Nix
flake that packages it and its dependencies (`gplaydl` and `gplay-cli` are vendored at
`pkgs/gplaydl` and `pkgs/gplay-cli`; `fdroidcl` and everything else are
pulled straight from nixpkgs).

```console
$ nix develop         # shellcheck, nixfmt, statix, actionlint, bats, + runtime deps
$ nix build .#declaroid
$ nix flake check     # bash -n + shellcheck + actionlint + the bats unit suite
$ statix check .
```

## Tests

- `tests/unit/` -- a [bats](https://github.com/bats-core/bats-core) suite
  covering the pure config/yq logic (`resolve_config`'s `imports:`
  handling, `app_rows`, `obtainium_rows`/`effective_obtainium_rows`,
  `list_extra_pkgs`) against fixture YAML, no device needed. Runs as part
  of `nix flake check`, or directly:

  ```console
  $ nix develop --command bats tests/unit
  ```

- `tests/e2e/` -- a bats suite that runs the real built binary against a
  real device or emulator: installs an app, `--enforce`-removes an
  unconfigured one, seeds an Obtainium repo, then uninstalls. CI runs this
  against a disposable emulator (see
  [`.github/workflows/e2e.yml`](../.github/workflows/e2e.yml)). To run it
  locally against a real connected device -- **this genuinely
  installs/uninstalls apps and enforces the test config, so only point it
  at a device you don't mind being modified**:

  ```console
  $ nix build .#declaroid -o result
  $ DECLAROID_BIN=./result/bin/declaroid nix develop --command bats tests/e2e
  ```

Keep this README in sync with the script's actual behavior -- see
[AGENTS.md](../AGENTS.md).
