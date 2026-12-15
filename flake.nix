{
  description = "Declarative Android app provisioning via adb, gplaydl, fdroidcl, and GitHub releases";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      forAllSystems = nixpkgs.lib.genAttrs [
        "aarch64-linux"
        "x86_64-linux"
        "aarch64-darwin"
      ];
    in
    {
      # Circus builds the emulator's inputs and the existing flake checks.
      hydraJobs.x86_64-linux = {
        packages = {
          inherit (self.packages.x86_64-linux) declaroid;
          bats = nixpkgs.legacyPackages.x86_64-linux.bats;
        };
        checks = self.checks.x86_64-linux;
      };

      packages = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          gplaydl = pkgs.python3Packages.callPackage ./pkgs/gplaydl { };
          gplay-cli = pkgs.callPackage ./pkgs/gplay-cli { };
          kernelsu-policy =
            if pkgs.stdenv.hostPlatform.isDarwin then
              null
            else
              pkgs.pkgsCross.aarch64-multiplatform.pkgsStatic.stdenv.mkDerivation {
                pname = "declaroid-kernelsu-policy";
                version = "0.1.0";
                src = ./kernelsu-policy.c;
                dontUnpack = true;
                buildPhase = "$CC -static -O2 -Wall -Wextra -Werror $src -o kernelsu-policy";
                installPhase = "install -Dm755 kernelsu-policy $out/bin/kernelsu-policy";
              };
          declaroid = pkgs.callPackage ./pkgs/declaroid { inherit gplaydl gplay-cli kernelsu-policy; };
        in
        {
          inherit gplaydl gplay-cli declaroid;
          default = declaroid;
        }
      );

      apps = forAllSystems (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.declaroid}/bin/declaroid";
        };
      });

      homeManagerModules.default = import ./nix/home-manager-module.nix { inherit self; };

      # lib.mkBundle pkgs { lockFile = ./android/mp4.lock.json; } -- the
      # APKs of a declaroid lock file as one directory (see nix/bundle.nix).
      lib.mkBundle = pkgs: pkgs.callPackage ./nix/bundle.nix { };

      # A device config as Nix modules (see docs/nix-configurations.md):
      #   lib.declaroidConfiguration { inherit pkgs; name = "phone"; modules = [ ./phone.nix ]; }
      # evaluates them like nixosSystem does a host; the result's
      # config.build.yaml is the config declaroid reads, config.build.bundle
      # its APKs. Home Manager's programs.declaroid.configurations takes it.
      lib.declaroidConfiguration =
        {
          pkgs,
          modules,
          name ? null,
          specialArgs ? { },
        }:
        nixpkgs.lib.evalModules {
          specialArgs = {
            inherit pkgs name;
          }
          // specialArgs;
          modules = [ self.declaroidModules.default ] ++ modules;
        };

      # The options of one device config, for lib.evalModules of your own.
      declaroidModules.default = import ./nix/device.nix { inherit self; };

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt);

      # `nix flake check` builds these: shellcheck + `bash -n` against the
      # main script and every test file (a real derivation, not just
      # flake-schema validation), an actionlint pass over the CI workflow,
      # plus the bats unit suite -- the same commands CI's lint/unit jobs
      # run, just also reachable with a single plain `nix flake check`.
      checks = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          shellcheck =
            pkgs.runCommand "declaroid-shellcheck"
              {
                nativeBuildInputs = [ pkgs.shellcheck ];
              }
              ''
                bash -n ${./declaroid}
                shellcheck ${./declaroid}
                shellcheck ${./tests/unit}/*.bats ${./tests/unit/helpers}/*.bash
                shellcheck ${./tests/e2e}/*.bats ${./tests/e2e/helpers}/*.bash
                touch "$out"
              '';

          hm-module = import ./tests/nix/hm-module.nix { inherit self pkgs; };

          configuration = import ./tests/nix/configuration.nix { inherit self pkgs; };

          bundle-requirefile = import ./tests/nix/bundle.nix { inherit self pkgs; };

          actionlint = pkgs.runCommand "declaroid-actionlint" { nativeBuildInputs = [ pkgs.actionlint ]; } ''
            actionlint ${./.github/workflows}/*.yml
            touch "$out"
          '';

          # Deliberately run with no LANG/LC_ALL override -- the Nix build
          # sandbox's default locale is effectively `C`, which is exactly
          # what caught a real, previously-latent bug (see ROW_SEP's
          # comment in declaroid): keeping this un-pinned means any future
          # locale-dependent regression fails `nix flake check` again
          # instead of silently only showing up on a stray non-UTF-8
          # deployment target.
          bats-unit =
            pkgs.runCommand "declaroid-bats-unit"
              {
                nativeBuildInputs = [
                  pkgs.bats
                  pkgs.yq-go
                  pkgs.jq
                  # the Google Play login helper's pty
                  pkgs.python3
                  # the signed F-Droid index jars of the fdroid_repo tests
                  pkgs.openssl
                  pkgs.unzip
                  # the F-Droid database tests
                  pkgs.sqlite
                ];
              }
              ''
                export DECLAROID_SCRIPT=${./declaroid}
                bats ${./tests/unit}
                touch "$out"
              '';
        }
      );

      devShells = forAllSystems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          default = pkgs.mkShell {
            packages = [
              # Runtime deps (mirrors pkgs/declaroid/default.nix's wrapProgram
              # PATH, minus the ones already ambient in a dev shell)
              pkgs.android-tools
              pkgs.yq-go
              pkgs.jq
              pkgs.python3
              pkgs.aapt
              pkgs.fdroidcl
              pkgs.openssl
              pkgs.unzip
              pkgs.sqlite
              pkgs.fzf

              # Lint/format/test tooling
              pkgs.shellcheck
              pkgs.nixfmt
              pkgs.statix
              pkgs.bats
              pkgs.actionlint
            ];
          };
        }
      );
    };
}
