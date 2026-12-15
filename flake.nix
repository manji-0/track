{
  description = "Personal work-context manager for humans and coding agents (CLI + Web UI, XDG SQLite)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # nixpkgs can lag behind stable Rust; build with the toolchain pinned in rust-toolchain.toml.
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      rust-overlay,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f (
            import nixpkgs {
              inherit system;
              overlays = [ rust-overlay.overlays.default ];
            }
          )
        );
      rustToolchain = pkgs: pkgs.rust-bin.fromRustupToolchainFile ./rust-toolchain.toml;
      rustPlatform =
        pkgs:
        pkgs.makeRustPlatform {
          cargo = rustToolchain pkgs;
          rustc = rustToolchain pkgs;
        };
      cargoToml = builtins.fromTOML (builtins.readFile ./Cargo.toml);
    in
    {
      packages = forAllSystems (pkgs: {
        track = (rustPlatform pkgs).buildRustPackage {
          pname = "track";
          inherit (cargoToml.package) version;

          src = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions [
              ./Cargo.toml
              ./Cargo.lock
              ./src
              ./tests
              ./templates
              ./static
              ./completions
            ];
          };

          cargoLock.lockFile = ./Cargo.lock;

          nativeBuildInputs = [ pkgs.installShellFiles ];
          # The cargo setup hook exports LIBSQLITE3_SYS_USE_PKG_CONFIG=1, which swaps rusqlite's
          # bundled SQLite for the system one. track relies on the bundled build (foreign keys on).
          dontCargoUseSystemLibs = true;
          nativeCheckInputs = [
            pkgs.git
            pkgs.jujutsu
          ];

          # Tests create git/jj repositories and write to $HOME.
          preCheck = ''
            export HOME=$(mktemp -d)
            git config --global user.email "nix@track.test"
            git config --global user.name "track-nix"
            git config --global init.defaultBranch master
          '';

          postInstall = ''
            installShellCompletion --cmd track \
              --bash completions/track.bash \
              --zsh completions/_track \
              --fish completions/track.fish
          '';

          meta = {
            inherit (cargoToml.package) description;
            homepage = cargoToml.package.repository;
            license = pkgs.lib.licenses.mit;
            mainProgram = "track";
          };
        };
        default = self.packages.${pkgs.stdenv.hostPlatform.system}.track;
      });

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = pkgs.lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.track;
        };
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          inputsFrom = [ self.packages.${pkgs.stdenv.hostPlatform.system}.track ];
          packages = [
            (rustToolchain pkgs)
            pkgs.rust-analyzer
            pkgs.python3
          ];
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}
