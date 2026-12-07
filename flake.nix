{
  outputs = { self }: {
    templates = {
      flake-parts = {
        path = ./flake-parts;
        description = "Empty flake-parts skeleton";
      };
      rust = {
        path = ./rust;
        description = "Rust devShell: rust-overlay + rust-toolchain.toml";
        welcomeText = ''
          # Rust
          - `git init && git add .` (flakes only see tracked files), then `nix develop`
          - `cargo init`, build once, and commit `Cargo.lock` (CI runs with `--locked`)
          - Toolchain lives in `rust-toolchain.toml`; outside the devShell it is ignored
          - CI / release: `nix flake init -t github:tooosay/templates#ghactions-rust`
        '';
      };
      tauri = {
        path = ./tauri;
        description = "Tauri v2 devShell: rust-overlay toolchain + WebKitGTK 4.1 libs + cargo-tauri + Node/pnpm";
        welcomeText = ''
          # Tauri
          - `git init && git add .` (flakes only see tracked files), then `nix develop`
          - Scaffold: `pnpm create tauri-app` (or `cargo tauri init` in an existing Vite project)
          - Run: `cargo tauri dev`; build: `cargo tauri build`
          - Linux renders with WebKitGTK, not Chromium: check the look in a real browser too
          - Blank or flickering window on some GPUs: `WEBKIT_DISABLE_DMABUF_RENDERER=1 cargo tauri dev`
        '';
      };
      ghactions-rust = {
        path = ./addons/ghactions/rust;
        description = "Addon: GitHub Actions CI + crates.io release for Rust";
        welcomeText = ''
          # GitHub Actions for Rust
          CI runs on `main` and PRs. Pushing tag `vX.Y.Z` (= Cargo version, on `main`) publishes to crates.io
          via Trusted Publishing, then creates a GitHub Release.

          Check before tagging (after `git fetch`): `bash .github/scripts/validate-release.sh vX.Y.Z`
          Tag with git (`git tag vX.Y.Z && git push origin vX.Y.Z`), not the Releases page:
          a release made there stays even if validation fails.

          ## Repository settings
          - Environment `publish`: allow deployments from tags `v*` only
          - Tag ruleset on `v*`: restrict creation, block updates and deletions

          ## First release of a new crate
          1. crates.io token: scopes `publish-new` + `publish-update`, limited to the crate, short expiry
          2. `gh secret set CRATES_IO_TOKEN --env publish` and `gh variable set CRATES_PUBLISH_MODE --body token`
          3. Push the tag
          4. crates.io: add a Trusted Publisher (workflow `release.yaml`, environment `publish`)
             and enable "trusted publishing only"
          5. `gh variable delete CRATES_PUBLISH_MODE`, `gh secret delete CRATES_IO_TOKEN --env publish`,
             revoke the token
        '';
      };
      default = self.templates.flake-parts;
    };
  };
}
