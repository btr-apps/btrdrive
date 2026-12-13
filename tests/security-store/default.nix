{ inputs ? (builtins.getFlake "git+file://${toString ../..}").inputs
, system ? builtins.currentSystem
}:
let
  pkgs = import inputs.nixpkgs { inherit system; };
  programs = import ../../nix/package.nix { inherit pkgs inputs; };
  contract = import ../security/contract.nix { inherit pkgs inputs; };
in (import ../lib/vm-test.nix { inherit pkgs inputs; }) {
  name = "btrdrive-security-store";
  nodes.machine = { ... }: { environment.systemPackages = [ programs.fake contract pkgs.curl ]; };
  scenario = ./Main.btrc;
}
