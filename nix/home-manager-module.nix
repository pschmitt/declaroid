# Home Manager module for declaroid, exposed as `homeManagerModules.default`
# by the flake. Curried on `self` so it can reach `self.packages.<system>`
# for the actual package -- everything below this line is the real module
# (config/lib/pkgs come from whichever Home Manager evaluation imports it).
{ self }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.declaroid;
  system = pkgs.stdenv.hostPlatform.system;
  yaml = pkgs.formats.yaml { };

  appModule = {
    freeformType = yaml.type;
    options = {
      name = lib.mkOption {
        type = lib.types.str;
        description = "Display name of the app.";
      };
      pkg = lib.mkOption {
        type = lib.types.str;
        description = "Android package id.";
      };
      apk = lib.mkOption {
        type = lib.types.nullOr lib.types.package;
        default = null;
        description = ''
          An APK built or fetched by Nix (`fetchurl`, an app's own
          package). It goes into the bundle, so `apply` installs it from
          there; the entry's `store:` remains the fallback.
        '';
      };
    };
  };

  deviceModule = {
    freeformType = yaml.type;
    options = {
      apps = lib.mkOption {
        type = lib.types.listOf (lib.types.submodule appModule);
        default = [ ];
        description = "The device's `apps:` entries (any declaroid app key).";
      };
      abi = lib.mkOption {
        type = lib.types.nullOr (lib.types.either lib.types.str (lib.types.listOf lib.types.str));
        default = null;
        example = "arm64-v8a";
        description = ''
          The CPU ABI(s) of the device (the config's top-level `abi:`; a list
          is an ordered preference). Picks the build of F-Droid,
          IzzyOnDroid and `fdroid_repo` apps that come in per-ABI builds
          when `declaroid lock` runs without the device, and the
          architecture of Google Play downloads.
        '';
      };
      lockFile = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        description = ''
          A `declaroid lock` file whose APKs go into the bundle (for a
          config kept as YAML in a repository).
        '';
      };
    };
  };

  # The YAML of a device: its settings as declaroid reads them.
  deviceConfig =
    device:
    lib.filterAttrs (_: v: v != null) (builtins.removeAttrs device [ "lockFile" ])
    // {
      apps = map (
        app: lib.filterAttrs (_: v: v != null) (builtins.removeAttrs app [ "apk" ])
      ) device.apps;
    };

  # One directory: apps.yaml, a meta config over devices/<name>.yaml.
  # declaroid resolves configs: next to the real path of apps.yaml, which is
  # this directory.
  # Real files, not links: a link would make realpath leave the directory.
  configDir = pkgs.runCommand "declaroid-config" { } (
    ''
      mkdir -p "$out/devices"
      cp ${
        yaml.generate "apps.yaml" {
          configs = map (name: "devices/${name}.yaml") (builtins.attrNames cfg.devices) ++ cfg.extraConfigs;
        }
      } "$out/apps.yaml"
    ''
    + lib.concatStrings (
      lib.mapAttrsToList (name: device: ''
        cp ${yaml.generate "${name}.yaml" (deviceConfig device)} "$out/devices/${name}.yaml"
      '') cfg.devices
    )
  );

  bundle = self.lib.mkBundle pkgs {
    name = "declaroid-bundle";
    lockFiles = lib.filter (f: f != null) (lib.mapAttrsToList (_: d: d.lockFile) cfg.devices);
    apks = lib.listToAttrs (
      lib.concatMap (
        device: map (app: lib.nameValuePair app.pkg app.apk) (lib.filter (app: app.apk != null) device.apps)
      ) (builtins.attrValues cfg.devices)
    );
  };
in
{
  options.programs.declaroid = {
    enable = lib.mkEnableOption "declaroid, declarative Android app/module provisioning over adb";

    package = lib.mkOption {
      type = lib.types.package;
      default = self.packages.${system}.default;
      description = "The declaroid package to install.";
    };

    bundle = lib.mkOption {
      type = lib.types.nullOr (lib.types.either lib.types.str lib.types.package);
      default = null;
      example = lib.literalExpression ''"path:''${config.home.homeDirectory}/dotfiles#android-apks"'';
      description = ''
        APK bundle `declaroid apply` installs from (see `lib.mkBundle` and
        docs/nix-bundles.md), written to
        `''${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/bundle`.

        A package puts the bundle into the Home Manager closure. A string
        is a flake installable that `apply` builds when it runs: the APKs
        are then substituted (or fetched) only on the hosts that actually
        run `apply`, and only once per change.
      '';
    };

    gplay = {
      email = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "me@example.org";
        description = ''
          Address of the Google account gplay-cli signs in as (exported as
          `DECLAROID_GPLAY_EMAIL`); needed with `aasTokenFile`.
        '';
      };
      aasTokenFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/run/secrets/declaroid-gplay-aas-token";
        description = ''
          Runtime path of a file holding the Google master token
          (`aas_et/...`) of that account (exported as
          `DECLAROID_GPLAY_AAS_TOKEN_FILE`). `declaroid` signs gplay-cli in
          with it, in a private temporary HOME, whenever a Google Play
          download needs the account. A string, not a path: the token must
          never be copied into the Nix store (use sops-nix or the like).
        '';
      };
      sessionFile = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "/run/secrets/declaroid-gplay-session.json";
        description = ''
          Runtime path of a gplay-cli `session.json` (exported as
          `DECLAROID_GPLAY_CLI_SESSION`), used before a login with
          `aasTokenFile`. A string, never a store path (it holds
          credentials).
        '';
      };
    };

    devices = lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule deviceModule);
      default = { };
      example = lib.literalExpression ''
        {
          phone = {
            device = "redfin";
            store = "gplay";
            enforce = true;
            apps = [
              { name = "Google Maps"; pkg = "com.google.android.apps.maps"; }
              { name = "Aurora Store"; pkg = "com.aurora.store"; store = "fdroid"; }
              {
                name = "My app";
                pkg = "org.example.app";
                store = "github";
                repo = "example/app";
                apk = pkgs.fetchurl { url = "https://example.org/app.apk"; hash = "sha256-..."; };
              }
            ];
          };
        }
      '';
      description = ''
        Device configs declared in Nix, one per attribute; each takes every
        top-level key of a declaroid config (`device`, `store`, `enforce`,
        `root`, `xposed`, `obtainium`, ...). They become
        `''${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/apps.yaml`, a meta
        config that applies them all, and their `apk`s and `lockFile`s
        become the default `bundle`. Conflicts with `configPath`.
      '';
    };

    extraConfigs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = lib.literalExpression ''[ "''${config.home.homeDirectory}/dotfiles/android/tablet.yaml" ]'';
      description = ''
        Absolute paths of device configs kept as YAML (for example in a
        checkout), applied together with `devices` by the generated meta
        config. Lets devices move to Nix one at a time.
      '';
    };

    configPath = lib.mkOption {
      type = lib.types.nullOr lib.types.path;
      default = null;
      example = lib.literalExpression ''"''${config.home.homeDirectory}/dotfiles/android/all.yaml"'';
      description = ''
        Out-of-store path declaroid should resolve as its default config
        (`''${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/apps.yaml`) when
        invoked with no `-c`/`--config`. Symlinked directly with
        `mkOutOfStoreSymlink` rather than copied into the Nix store: a
        *meta-config*'s `configs:` fan-out list (see declaroid's own
        docs/config.md) is resolved relative to the config file's own on-disk
        directory, which only exists in a real checkout -- a store copy
        would have no sibling device files to find.

        This is also why `$DECLAROID_CONFIG` alone isn't a reliable way to
        point at the same file: any shell whose environment was
        established before that variable existed (a long-lived tmux pane,
        a stale SSH session predating the change) never re-sources it and
        silently falls back to whatever `apps.yaml` happens to already be
        at that default path -- which, under `apply --enforce`, can mean
        offering to uninstall every app the *intended* config actually
        declares. Managing the default path itself via this option instead
        makes it correct in every context (cron, a systemd unit, a brand
        new login) with no dependency on session-variable sourcing at all.

        Leave as `null` to not manage
        `''${XDG_CONFIG_HOME:-$HOME/.config}/declaroid/apps.yaml` at all.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.devices == { } || cfg.configPath == null;
        message = "programs.declaroid: set either devices or configPath, not both.";
      }
      {
        assertion = cfg.gplay.aasTokenFile == null || cfg.gplay.email != null;
        message = "programs.declaroid.gplay.aasTokenFile needs programs.declaroid.gplay.email.";
      }
      {
        assertion = lib.all (f: f == null || !(lib.hasPrefix builtins.storeDir f)) [
          cfg.gplay.aasTokenFile
          cfg.gplay.sessionFile
        ];
        message = "programs.declaroid.gplay: aasTokenFile and sessionFile are credentials and must not be in the Nix store.";
      }
    ];

    home.packages = [ cfg.package ];

    # With an account configured, declaroid defaults to the gplay-cli
    # backend (see docs/stores.md).
    home.sessionVariables = lib.filterAttrs (_: v: v != null) {
      DECLAROID_GPLAY_EMAIL = cfg.gplay.email;
      DECLAROID_GPLAY_AAS_TOKEN_FILE = cfg.gplay.aasTokenFile;
      DECLAROID_GPLAY_CLI_SESSION = cfg.gplay.sessionFile;
    };

    programs.declaroid.bundle = lib.mkIf (cfg.devices != { }) (lib.mkDefault bundle);

    xdg.configFile = {
      "declaroid/bundle" = lib.mkIf (cfg.bundle != null) (
        if lib.isString cfg.bundle then { text = cfg.bundle + "\n"; } else { source = cfg.bundle; }
      );

      # The device configs too, for `declaroid -c ~/.config/declaroid/devices/NAME.yaml`.
      "declaroid/devices" = lib.mkIf (cfg.devices != { }) {
        source = "${configDir}/devices";
      };

      "declaroid/apps.yaml" = lib.mkMerge [
        (lib.mkIf (cfg.configPath != null) {
          source = config.lib.file.mkOutOfStoreSymlink cfg.configPath;
        })
        (lib.mkIf (cfg.devices != { }) { source = "${configDir}/apps.yaml"; })
      ];
    };
  };
}
