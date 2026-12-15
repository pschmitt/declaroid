# Evaluates lib.declaroidConfiguration with a shared module and a device
# module, then checks the merged config, the generated YAML and the
# option types.
{ self, pkgs }:
let
  inherit (pkgs) lib;
  apk = pkgs.writeText "fake.apk" "not really an apk";

  # A shared module, like a YAML fragment: defaults and a list of apps.
  shared = {
    store = lib.mkDefault "gplay";
    enforce = lib.mkDefault true;
    settings = {
      clock = "24h";
      raw = [
        {
          namespace = "global";
          key = "adb_allowed_connection_time";
          value = "0";
        }
      ];
    };
    apps = [
      {
        name = "Maps";
        pkg = "com.google.android.apps.maps";
      }
      {
        name = "Banking";
        pkg = "com.example.bank";
      }
      {
        name = "Dropped";
        pkg = "com.example.dropped";
      }
    ];
    modules.zygisksu = {
      name = "Zygisk Next";
      source = "github";
      repo = "Dr-TSNG/ZygiskNext";
    };
    root.grants = [ "com.example.terminal" ];
  };

  device = {
    imports = [ shared ];
    device = "redfin";
    enforce = false;
    settings.charging_limit = 70;
    yamlImports = [ "/home/me/android/imports/base.yaml" ];
    lockPath = "/home/me/android/phone.lock.json";
    root = {
      framework = "apatch";
      superkey_file = "/home/me/apatch.key";
      grants = [ "com.example.automation" ];
    };
    apps = {
      "com.example.bank".state.installed = false;
      "com.example.dropped".enable = false;
      "org.example.mine" = {
        name = "Mine";
        rootGrant = true;
        store = "github";
        repo = "example/mine";
        inherit apk;
      };
    };
    modules.zygisksu.enable = false;
    modules.magic_mount_rs = {
      name = "Magic Mount-rs";
      source = "github";
      repo = "Tools-cx-app/meta-magic_mount-rs";
    };
  };

  phone = self.lib.declaroidConfiguration {
    inherit pkgs;
    name = "phone";
    modules = [ device ];
  };
  inherit (phone.config.build) config;

  lockPathFor =
    module:
    (self.lib.declaroidConfiguration {
      inherit pkgs;
      name = "lock";
      modules = [ module ];
    }).config.build.config.lock_file or null;

  fails =
    module:
    !(builtins.tryEval (
      builtins.deepSeq
        (self.lib.declaroidConfiguration {
          inherit pkgs;
          name = "bad";
          modules = [ module ];
        }).config.build.config
        true
    )).success;
in
assert config.device == "redfin";
assert config.store == "gplay";
assert config.enforce == false;
assert
  config.settings == {
    clock = "24h";
    charging_limit = 70;
    raw = [
      {
        namespace = "global";
        key = "adb_allowed_connection_time";
        value = "0";
      }
    ];
  };
assert config.root.framework == "apatch";
assert config.root.superkey_file == "/home/me/apatch.key";
assert
  lib.sort lib.lessThan config.root.grants == [
    "com.example.automation"
    "com.example.terminal"
  ];
assert !(config.root ? enabled);
assert config.imports == [ "/home/me/android/imports/base.yaml" ];
assert config.lock_file == "/home/me/android/phone.lock.json";
assert
  map (app: app.pkg) config.apps == [
    "com.example.bank"
    "com.google.android.apps.maps"
    "org.example.mine"
  ];
assert (lib.head config.apps).state.installed == false;
assert (lib.findFirst (app: app.pkg == "org.example.mine") null config.apps).rootGrant;
assert map (m: m.id) config.modules == [ "magic_mount_rs" ];
assert !(config ? yamlImports || config ? lockPath || config ? build);
assert phone.config.build.apks == { "org.example.mine" = apk; };
# lockPath defaults to lockFile's path in its source tree.
assert
  lockPathFor {
    lockFile = builtins.toFile "x.json" "{}";
  } == null;
assert
  lockPathFor {
    lockFile = ./fixtures/play.lock.json;
  } == (
    let
      m = builtins.match "${builtins.storeDir}/[^/]+/(.+)" (toString ./fixtures/play.lock.json);
    in
    if m != null then lib.head m else toString ./fixtures/play.lock.json
  );
# Typed options and conflicting definitions fail the evaluation.
assert fails { settings.charging_limit = 150; };
assert fails {
  apps."org.example.invalid" = {
    name = "Invalid";
    rootGrant = "yes";
  };
};
assert fails { settings.clock = "25h"; };
assert fails {
  imports = [ { store = "fdroid"; } ];
  store = "gplay";
};
assert !(fails { settings.charging_limit = false; });
pkgs.runCommand "declaroid-configuration"
  {
    nativeBuildInputs = [ pkgs.yq-go ];
  }
  ''
    yaml=${phone.config.build.yaml}
    [ "$(yq -r '.device' "$yaml")" = redfin ]
    [ "$(yq -r '.apps | length' "$yaml")" = 3 ]
    [ "$(yq -r '.apps[2] | has("apk")' "$yaml")" = false ]
    [ "$(yq -r '.settings.charging_limit' "$yaml")" = 70 ]
    cmp ${apk} ${phone.config.build.bundle}/org.example.mine.apk
    touch "$out"
  ''
