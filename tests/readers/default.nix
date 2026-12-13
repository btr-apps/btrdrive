{ inputs ? (builtins.getFlake "git+file://${toString ../..}").inputs
, system ? builtins.currentSystem
, mutation ? ""  # a change to the client's source that takes one rule away; the scenario must then fail
}:
let
  pkgs = import inputs.nixpkgs { inherit system; };
  programs = import ../../nix/package.nix { inherit pkgs inputs; };
  btrdrive = if mutation == "" then programs.btrdrive else programs.btrdrive.overrideAttrs (_: { postPatch = mutation; });
  ask = pkgs.writeShellScriptBin "btrdrive-test-ask" ''echo "$1|$2" >> /tmp/asked'';  # stands in for the dialog: records the question
in (import ../lib/vm-test.nix { inherit pkgs inputs; }) {
  name = "btrdrive-readers";
  nodes.machine = { ... }: {
    boot.kernelModules = [ "fuse" ];
    environment.systemPackages = [ btrdrive programs.fake ask pkgs.curl pkgs.attr pkgs.python3 ];
    virtualisation.memorySize = 2048;
  };
  scenario = ./Main.btrc;
  settings = pkgs.lib.optionalAttrs (mutation != "") { patienceSeconds = 30; };  # a rule cut out shows as a wait that never ends
  extraFiles = [ ../Fixture.btrc ];
}
