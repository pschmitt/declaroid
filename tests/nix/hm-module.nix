# Evaluates the Home Manager module's `devices` option against a stand-in
# for the few Home Manager options it sets, then checks the generated
# config and bundle. No Home Manager input needed.
{ self, pkgs }:
let
  inherit (pkgs) lib;
  fileType = lib.types.attrsOf (
    lib.types.submodule {
      options = {
        source = lib.mkOption { type = lib.types.either lib.types.path lib.types.str; };
        text = lib.mkOption {
          type = lib.types.nullOr lib.types.lines;
          default = null;
        };
      };
    }
  );
  stubs = {
    options = {
      assertions = lib.mkOption {
        type = lib.types.listOf lib.types.attrs;
        default = [ ];
      };
      home.sessionVariables = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = { };
      };
      home.packages = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ ];
      };
      xdg.configFile = lib.mkOption {
        type = fileType;
        default = { };
      };
      lib = lib.mkOption {
        type = lib.types.attrs;
        default = { };
      };
    };
  };
  apk = pkgs.writeText "fake.apk" "not really an apk";
  eval = lib.evalModules {
    specialArgs = { inherit pkgs; };
    modules = [
      stubs
      self.homeManagerModules.default
      {
        programs.declaroid = {
          enable = true;
          extraConfigs = [ "/home/me/android/tablet.yaml" ];
          gplay = {
            email = "me@example.org";
            aasTokenFile = "/run/secrets/gplay-aas-token";
            sessionFile = "/run/secrets/gplay-session.json";
          };
          configurations.watch = self.lib.declaroidConfiguration {
            inherit pkgs;
            name = "watch";
            modules = [
              {
                device = "watchy";
                apps."org.example.watch".name = "Watch";
              }
            ];
          };
          devices.phone = {
            device = "redfin";
            store = "gplay";
            enforce = true;
            apps = [
              {
                name = "Maps";
                pkg = "com.google.android.apps.maps";
              }
              {
                name = "Mine";
                pkg = "org.example.mine";
                store = "github";
                repo = "example/mine";
                inherit apk;
              }
            ];
          };
        };
      }
    ];
  };
  inherit (eval.config) xdg;
  failed = lib.filter (a: !a.assertion) eval.config.assertions;
  # The credentials' paths stay runtime strings; a store path or a token
  # file without an email is refused.
  bad = lib.evalModules {
    specialArgs = { inherit pkgs; };
    modules = [
      stubs
      self.homeManagerModules.default
      {
        programs.declaroid = {
          enable = true;
          gplay.aasTokenFile = "${pkgs.writeText "token" "x"}";
        };
      }
    ];
  };
  badFailed = lib.filter (a: !a.assertion) bad.config.assertions;
in
assert failed == [ ];
assert lib.length badFailed == 2;
assert
  eval.config.home.sessionVariables == {
    DECLAROID_GPLAY_EMAIL = "me@example.org";
    DECLAROID_GPLAY_AAS_TOKEN_FILE = "/run/secrets/gplay-aas-token";
    DECLAROID_GPLAY_CLI_SESSION = "/run/secrets/gplay-session.json";
  };
pkgs.runCommand "declaroid-hm-module"
  {
    nativeBuildInputs = [ pkgs.yq-go ];
  }
  ''
    apps=${xdg.configFile."declaroid/apps.yaml".source}
    dir=$(dirname "$(realpath "$apps")")
    [ "$(yq -r '.configs[0]' "$apps")" = devices/phone.yaml ]
    [ "$(yq -r '.configs[1]' "$apps")" = devices/watch.yaml ]
    [ "$(yq -r '.configs[2]' "$apps")" = /home/me/android/tablet.yaml ]
    [ "$(yq -r '.apps[0].pkg' "$dir/devices/watch.yaml")" = org.example.watch ]
    phone="$dir/devices/phone.yaml"
    [ "$(yq -r '.device' "$phone")" = redfin ]
    [ "$(yq -r '.enforce' "$phone")" = true ]
    [ "$(yq -r '.apps | length' "$phone")" = 2 ]
    [ "$(yq -r '.apps[1].repo' "$phone")" = example/mine ]
    # apk is Nix-only, not a declaroid key
    [ "$(yq -r '.apps[1] | has("apk")' "$phone")" = false ]
    [ "$(yq -r '.device' ${xdg.configFile."declaroid/devices".source}/phone.yaml)" = redfin ]
    bundle=${xdg.configFile."declaroid/bundle".source}
    cmp ${apk} "$bundle/org.example.mine.apk"
    [ ! -e "$bundle/com.google.android.apps.maps.apk" ]
    touch "$out"
  ''
