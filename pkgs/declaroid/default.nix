{
  lib,
  stdenvNoCC,
  makeWrapper,
  installShellFiles,
  android-tools,
  yq-go,
  curl,
  jq,
  coreutils,
  gnugrep,
  gawk,
  gnused,
  findutils,
  util-linux,
  python3,
  aapt,
  gplaydl,
  gplay-cli,
  fdroidcl,
  openssl,
  unzip,
  sqlite,
  fzf,
  nix,
  kernelsu-policy,
}:

stdenvNoCC.mkDerivation {
  pname = "declaroid";
  version = "0.1.0";

  src = ../..;

  nativeBuildInputs = [
    makeWrapper
    installShellFiles
  ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 declaroid "$out/bin/declaroid"
    installShellCompletion --zsh completions/_declaroid
    wrapProgram "$out/bin/declaroid" ${
      lib.optionalString (
        kernelsu-policy != null
      ) ''--set-default DECLAROID_KERNELSU_HELPER "${kernelsu-policy}/bin/kernelsu-policy"''
    } \
      --prefix PATH : ${
        lib.makeBinPath [
          android-tools
          yq-go
          curl
          jq
          coreutils
          gnugrep
          gawk
          gnused
          findutils
          util-linux
          # the pty helper that signs gplay-cli in with a master token
          python3
          aapt
          gplaydl
          gplay-cli
          fdroidcl
          # checks the signature of a third-party F-Droid repo's index
          openssl
          unzip
          # adds repos to a rooted device's F-Droid database
          sqlite
          fzf
        ]
      } \
      --suffix PATH : ${
        # Builds the APK bundle (`bundle: <flake>#<attr>`). A suffix, so the
        # host's own nix (its version and settings) wins where there is one,
        # e.g. in a shell; services such as adbhub's have none on PATH.
        lib.makeBinPath [ nix ]
      }

    runHook postInstall
  '';

  meta = {
    description = "Declarative Android app provisioning via adb, gplaydl, fdroidcl, and GitHub releases";
    homepage = "https://github.com/pschmitt/declaroid";
    license = lib.licenses.gpl3Plus;
    maintainers = with lib.maintainers; [ pschmitt ];
    mainProgram = "declaroid";
    platforms = lib.platforms.linux ++ lib.platforms.darwin;
  };
}
