{
  lib,
  rustPlatform,
  fetchCrate,
}:

rustPlatform.buildRustPackage rec {
  pname = "gplay-cli";
  version = "0.2.0";

  # From crates.io, not GitHub: the repository does not commit its
  # Cargo.lock (it is git-ignored), the published crate ships it.
  src = fetchCrate {
    inherit pname version;
    hash = "sha256-+k/zNA65qV2m9iCY0qe7fM3HUFb8xa2W1LvG9Ymw8tI=";
  };

  cargoHash = "sha256-jQqekqccjgaBpr1E2/ArdN/0ZJvy5kHDFmUdbPslyaw=";

  # The tests include local TLS/SOCKS proxy servers.
  doCheck = false;

  meta = {
    description = "Google Play Store APK downloader and installer (anonymous or with an account), in Rust";
    homepage = "https://github.com/vichhka-git/gplay-cli";
    changelog = "https://github.com/vichhka-git/gplay-cli/releases/tag/v${version}";
    license = [
      lib.licenses.mit
      lib.licenses.asl20
    ];
    maintainers = [ lib.maintainers.pschmitt ];
    mainProgram = "gplay-cli";
  };
}
