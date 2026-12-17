# The options of one declaroid device config, as a module: what
# `lib.declaroidConfiguration` evaluates and what each of the Home Manager
# module's `programs.declaroid.devices.<name>` is. Every top-level key of a
# declaroid config is accepted (freeform); the options below add types,
# merging and the build outputs. Curried on `self` for `self.lib.mkBundle`.
{ self }:
{
  config,
  lib,
  pkgs,
  name,
  ...
}:
let
  inherit (lib) mkOption types;

  # Freeform values: anything YAML can hold. Equal definitions merge,
  # unequal scalars conflict (use lib.mkDefault/mkForce), lists concatenate,
  # attribute sets merge key by key.
  freeform = types.attrsOf types.anything;

  # Where `declaroid lock` should write FILE: its path inside its source
  # tree when FILE is in the Nix store (a flake's ./android/x.lock.json is
  # /nix/store/<hash>-source/android/x.lock.json), FILE itself outside the
  # store, and nowhere (null) for a store file of its own.
  lockPathOf =
    file:
    let
      path = toString file;
      inTree = builtins.match "${builtins.storeDir}/[^/]+/(.+)" path;
    in
    if file == null then
      null
    else if inTree != null then
      lib.head inTree
    else if lib.hasPrefix "${builtins.storeDir}/" path then
      null
    else
      path;

  # A list of entries, or an attribute set keyed by `key`: lists from
  # several modules turn into one attribute set, so a device can change or
  # drop one entry that a shared module declares.
  listOrAttrsOf =
    key: elemType:
    types.coercedTo (types.listOf (types.attrsOf types.anything)) (
      entries: lib.listToAttrs (map (e: lib.nameValuePair e.${key} e) entries)
    ) (types.attrsOf elemType);

  appModule =
    { name, ... }:
    {
      freeformType = freeform;
      options = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = ''
            Whether the config lists this app at all. `false` leaves it out
            (declaroid then neither installs nor, under `enforce`, removes
            it); use `state.installed = false` to have it removed.
          '';
        };
        name = mkOption {
          type = types.str;
          description = "Display name of the app.";
        };
        pkg = mkOption {
          type = types.str;
          default = name;
          defaultText = lib.literalMD "the attribute name";
          description = "Android package id.";
        };
        rootGrant = mkOption {
          type = types.nullOr types.bool;
          default = null;
          description = "Grant this app root access, like adding its package to root.grants.";
        };
        apk = mkOption {
          type = types.nullOr types.package;
          default = null;
          description = ''
            An APK built or fetched by Nix (`fetchurl`, an app's own
            package). It goes into the bundle, so `apply` installs it from
            there; the entry's `store:` remains the fallback.
          '';
        };
      };
    };

  moduleModule =
    { name, ... }:
    {
      freeformType = freeform;
      options = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = "Whether the config lists this root module at all.";
        };
        id = mkOption {
          type = types.str;
          default = name;
          defaultText = lib.literalMD "the attribute name";
          description = "Module id (`/data/adb/modules/<id>`).";
        };
      };
    };

  nullOr =
    t: description:
    mkOption {
      type = types.nullOr t;
      default = null;
      inherit description;
    };

  # Drops what is not set, recursively through attribute sets.
  clean =
    v:
    if lib.isAttrs v && !lib.isDerivation v then
      lib.mapAttrs (_: clean) (lib.filterAttrs (_: x: x != null) v)
    else if lib.isList v then
      map clean v
    else
      v;

  enabled = attrs: lib.filter (e: e.enable) (lib.attrValues attrs);

  # Left out of the YAML when empty.
  emptyDroppable = [
    "keep"
    "apps"
    "modules"
    "settings"
    "root"
  ];
in
{
  freeformType = freeform;

  options = {
    device = nullOr (types.either types.str (types.listOf types.str)) ''
      The device(s) this config is for: a codename (`ro.product.device`),
      model, serial or host; see declaroid's docs/config.md.
    '';
    store = nullOr types.str "Default store of the apps (`gplay`, `fdroid`, ...).";
    enforce = nullOr types.bool "Remove apps that the config does not list.";
    grant_permissions = nullOr types.bool "Grant runtime permissions without prompts.";
    abi = nullOr (types.either types.str (types.listOf types.str)) ''
      The CPU ABI(s) of the device (a list is an ordered preference). Picks
      the build of F-Droid, IzzyOnDroid and `fdroid_repo` apps that come in
      per-ABI builds when `declaroid lock` runs without the device, and the
      architecture of Google Play downloads.
    '';

    keep = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [
        "de.example.bank"
        "dev.me.*.debug"
      ];
      description = ''
        Package ids (or globs) of apps that stay on the device but are not
        managed by this config: `--enforce` and `diff --full` never treat
        them as extra.
      '';
    };

    apps = mkOption {
      type = listOrAttrsOf "pkg" (types.submodule appModule);
      default = { };
      example = lib.literalExpression ''
        {
          "com.google.android.apps.maps".name = "Google Maps";
          "com.aurora.store" = { name = "Aurora Store"; store = "fdroid"; };
        }
      '';
      description = ''
        The apps, keyed by package id; each takes every key of a declaroid
        `apps:` entry. A list of entries (as in YAML) works too.
      '';
    };

    modules = mkOption {
      type = listOrAttrsOf "id" (types.submodule moduleModule);
      default = { };
      description = ''
        The root modules, keyed by module id; each takes every key of a
        declaroid `modules:` entry. A list of entries works too.
      '';
    };

    root = mkOption {
      type = types.submodule {
        freeformType = freeform;
        options = {
          enabled = nullOr types.bool "Set to `false` to skip root handling entirely.";
          framework = nullOr (types.enum [
            "apatch"
            "magisk"
            "kernelsu"
          ]) "The root framework (auto-detected when unset).";
          superkey_file = nullOr types.str ''
            APatch only: the path of a file on this machine that holds the
            superkey, so that `root.grants` apply without a reboot. A string,
            not a path: a Nix path would copy the key into the store.
          '';
          grants = nullOr (types.listOf types.str) ''
            Package ids that get su: declaroid's `root.grants`. `apply`
            grants it to the installed ones (Magisk at once, APatch after a
            reboot unless `superkey_file` is set) and leaves other grants alone, unless `--enforce`
            revokes them (`[ ]` then revokes every grant). The lists of the
            YAML `imports` add up with it.
          '';
        };
      };
      default = { };
      description = "Root handling (declaroid's `root:`).";
    };

    settings = mkOption {
      type = types.submodule {
        freeformType = freeform;
        options = {
          clock = nullOr (types.enum [
            "12h"
            "24h"
          ]) "Clock format.";
          hostname = nullOr types.str "The Android device name.";
          battery_percentage = nullOr types.bool "Show the battery percentage.";
          charging_limit = nullOr (types.either (types.ints.between 1 100) (types.enum [ false ])) ''
            Stop charging at this percentage (`false`: no limit). Which
            values a device offers depends on its vendor; see declaroid's
            docs/config.md.
          '';
          slow_charging = nullOr types.bool "Asus \"Steady charging\".";
          raw = mkOption {
            type = types.listOf (types.attrsOf types.anything);
            default = [ ];
            description = "Other SettingsProvider values (`namespace`, `key`, `value`).";
          };
        };
      };
      default = { };
      description = "Android settings (declaroid's `settings:`).";
    };

    yamlImports = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "/home/me/android/imports/base.yaml" ];
      description = ''
        Absolute paths of YAML config fragments for declaroid's own
        `imports:` (resolved when declaroid runs, not by Nix). Nix modules
        go into the module system's `imports` instead.
      '';
    };

    lockFile = mkOption {
      type = types.nullOr types.path;
      default = null;
      description = ''
        A `declaroid lock` file whose APKs go into the bundle.
      '';
    };

    lockPath = mkOption {
      type = types.nullOr types.str;
      default = lockPathOf config.lockFile;
      defaultText = lib.literalMD ''
        `lockFile`'s path inside its source tree (`android/phone.lock.json`
        for `./android/phone.lock.json` in a flake), or `lockFile` itself
        when it is outside the Nix store
      '';
      example = "android/phone.lock.json";
      description = ''
        Where `declaroid lock` writes and `fetch` reads (`lock_file:`). A
        relative path is relative to the source checkout: the Home Manager
        module resolves it against `programs.declaroid.source`, and
        declaroid itself against the config's directory. `null` puts the
        lock file next to the config (`.lock.json`), which for a generated
        config is the read-only Nix store.
      '';
    };

    build = {
      config = mkOption {
        type = types.attrsOf types.anything;
        readOnly = true;
        description = "The device config as declaroid reads it.";
      };
      apks = mkOption {
        type = types.attrsOf types.package;
        readOnly = true;
        description = "The `apk`s of the apps, by package id.";
      };
      yaml = mkOption {
        type = types.package;
        readOnly = true;
        description = "The device config as a YAML file.";
      };
      bundle = mkOption {
        type = types.package;
        readOnly = true;
        description = "The APK bundle of `lockFile` and the apps' `apk`s.";
      };
    };
  };

  config.build = {
    config = lib.filterAttrs (n: v: !(lib.elem n emptyDroppable && (v == [ ] || v == { }))) (
      clean (
        removeAttrs config [
          "_module"
          "build"
          "yamlImports"
          "lockFile"
          "lockPath"
        ]
        // {
          apps = map (
            app:
            removeAttrs app [
              "enable"
              "apk"
            ]
          ) (enabled config.apps);
          modules = map (m: removeAttrs m [ "enable" ]) (enabled config.modules);
          settings = config.settings // lib.optionalAttrs (config.settings.raw == [ ]) { raw = null; };
        }
        # A shorthand Home Manager definition can still spell it `imports`.
        // lib.optionalAttrs (config.yamlImports != [ ] || config ? imports) {
          imports = (config.imports or [ ]) ++ config.yamlImports;
        }
        // lib.optionalAttrs (config.lockPath != null) { lock_file = config.lockPath; }
      )
    );

    apks = lib.listToAttrs (
      map (app: lib.nameValuePair app.pkg app.apk) (
        lib.filter (app: app.apk != null) (enabled config.apps)
      )
    );

    yaml = (pkgs.formats.yaml { }).generate "${
      if name != null then name else "declaroid"
    }.yaml" config.build.config;

    bundle = self.lib.mkBundle pkgs {
      name = "declaroid-bundle${lib.optionalString (name != null) "-${name}"}";
      lockFiles = lib.optional (config.lockFile != null) config.lockFile;
      inherit (config.build) apks;
    };
  };
}
