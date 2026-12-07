{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, rust-overlay, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ rust-overlay.overlays.default ];
      };
      toolchain = pkgs.rust-bin.fromRustupToolchainFile ./rust-toolchain.toml;
    in
    {
      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          toolchain
          pkg-config
          cargo-tauri
          nodejs
          pnpm
        ];
        # Tauri v2 on Linux, as in the NixOS wiki: webkitgtk_4_1 brings GTK 3, libsoup 3, glib and dbus.
        # Libraries go in buildInputs: pkg-config only finds those.
        buildInputs = with pkgs; [
          librsvg
          webkitgtk_4_1
        ];
        shellHook = ''
          # file dialogs need GSettings schemas (GSETTINGS_SCHEMAS_PATH is set by the inputs)
          export XDG_DATA_DIRS="$GSETTINGS_SCHEMAS_PATH''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"
        '';
      };
      formatter.${system} = pkgs.nixfmt;
    };
}
