{ inputs ? (builtins.getFlake "git+file://${toString ../..}").inputs
, system ? builtins.currentSystem
}:
let
  pkgs = import inputs.nixpkgs { inherit system; };
  programs = import ../../nix/package.nix { inherit pkgs inputs; };
  contract = (inputs.btrc.lib.buildPackage pkgs) {
    name = "btrdrive-security-contract";
    src = (import ../lib/test-source.nix { inherit pkgs inputs; }) {
      root = ../..;
      fileset = pkgs.lib.fileset.unions [
        ./Main.btrc
        ../btrc.toml
        (pkgs.lib.fileset.fileFilter (file: file.hasExt "btrc" || file.hasExt "h" || file.name == "btrc.toml" || file.name == "btrc.lock") ../../src)
      ];
    };
    programs.btrdrive-security-contract = "tests/security/Main.btrc";
  };
in pkgs.runCommand "btrdrive-security" { nativeBuildInputs = [ pkgs.curl ]; } ''
  ${programs.fake}/bin/btrdrive-fake 18479 > fake.log &
  fake=$!
  for attempt in $(seq 50); do grep -q READY fake.log && break; sleep 0.1; done
  mkdir scratch
  ${contract}/bin/btrdrive-security-contract 18479 "$PWD/scratch" || { kill $fake; exit 1; }
  kill $fake
  touch $out
''
