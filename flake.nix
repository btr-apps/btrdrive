{
  description = "btrdrive: Google Drive at a mount point, every file in place, downloaded when opened";

  inputs = {
    btrc.url = "github:btr-apps/btrc";
    nixpkgs.follows = "btrc/nixpkgs";
    nixpkgs-darwin.follows = "btrc/nixpkgs-darwin";
  };

  outputs = { self, nixpkgs, nixpkgs-darwin, btrc }@inputs:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      each = body: nixpkgs.lib.genAttrs systems body;
      pkgsFor = system:
        import (if nixpkgs.lib.hasSuffix "-darwin" system then nixpkgs-darwin else nixpkgs) { inherit system; };
      # A check is a test's default.nix, given this flake's inputs. `unit-` checks build and run a program;
      # `vm-` checks boot a NixOS guest and need KVM.
      test = system: path: import path { inherit inputs system; };
    in {
      packages = each (system:
        let programs = import ./nix/package.nix { pkgs = pkgsFor system; inherit inputs; };
        in { inherit (programs) btrdrive tray ask status fake nautilusMenu; default = programs.btrdrive; });

      nixosModules.default = import ./nix/module.nix { inherit inputs; };

      checks = each (system: {
        unit-planner = test system ./tests/planner;
        unit-remote = test system ./tests/remote;
        unit-security = test system ./tests/security;
        unit-nautilus = self.packages.${system}.nautilusMenu;
      } // builtins.listToAttrs (map (name: { name = "vm-${name}"; value = test system (./tests + "/${name}"); })
        [ "store" "security-store" "door" "readers" "writes" "convergence" "pinning" "placement" "crashes" "held" "held-placed" "refusals" "dialog" "tray" "module" "mutations" ]));

      # Longer forms of checks, for a run that is not waited on: `nix build .#nightly.x86_64-linux.convergence-seeds`.
      nightly = each (system: {
        convergence-seeds = import ./tests/convergence { inherit inputs system; seeds = [ "20261113" "7" "424242" ]; };
        profile-sync = import ./tests/profile { inherit inputs system; };  # a measurement: where a sync's processor time goes
      });

      devShells = nixpkgs.lib.genAttrs (systems ++ [ "aarch64-darwin" ]) (system: {
        default = (pkgsFor system).mkShell {
          packages = [
            btrc.packages.${system}.btrc-build-shell
            btrc.packages.${system}.btrc-format-shell
            btrc.packages.${system}.btrcpy
            btrc.packages.${system}.btrc-native-plan
            (pkgsFor system).pkg-config
          ];
        };
      });
    };
}
