{ inputs ? (builtins.getFlake "git+file://${toString ../..}").inputs
, system ? builtins.currentSystem
}:
let
  pkgs = import inputs.nixpkgs { inherit system; };
  programs = import ../../nix/package.nix { inherit pkgs inputs; };
  contract = import ./contract.nix { inherit pkgs inputs; };
in pkgs.runCommand "btrdrive-security" { nativeBuildInputs = [ pkgs.curl ]; } ''
  ${programs.fake}/bin/btrdrive-fake 18479 > fake.log &
  fake=$!
  for attempt in $(seq 50); do grep -q READY fake.log && break; sleep 0.1; done
  mkdir scratch
  ${contract}/bin/btrdrive-security-contract 18479 "$PWD/scratch" sandbox || { kill $fake; exit 1; }
  kill $fake
  touch $out
''
