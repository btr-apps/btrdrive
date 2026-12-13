{ inputs ? (builtins.getFlake "git+file://${toString ../..}").inputs
, system ? builtins.currentSystem
, seeds ? [ "20261113" ]  # each is one random run of 120 operations; the nightly node gives three
}:
let
  pkgs = import inputs.nixpkgs { inherit system; };
  programs = import ../../nix/package.nix { inherit pkgs inputs; };
  build = inputs.btrc.lib.buildPackage pkgs;
  convergenceTools = build {
    name = "btrdrive-convergence-tools";
    src = pkgs.lib.fileset.toSource {
      root = ./.;
      fileset = pkgs.lib.fileset.unions [ ./Operations.btrc ./Tree.btrc ];
    };
    programs = {
      btrdrive-convergence-ops = "Operations.btrc";
      btrdrive-convergence-tree = "Tree.btrc";
    };
  };
in (import ../lib/vm-test.nix { inherit pkgs inputs; }) {
  name = "btrdrive-convergence";
  nodes.machine = { ... }: {
    boot.kernelModules = [ "fuse" ];
    environment.systemPackages = [ programs.btrdrive programs.fake convergenceTools pkgs.curl pkgs.attr pkgs.python3 ];
    virtualisation.memorySize = 2048;
  };
  scenario = ./Main.btrc;
  settings = { inherit seeds; };
  extraFiles = [ ../Fixture.btrc ];
}
