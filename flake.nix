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
      };
      default = self.templates.flake-parts;
    };
  };
}
