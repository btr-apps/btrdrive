{ pkgs, inputs }:
(inputs.btrc.lib.buildPackage pkgs) {
  name = "btrdrive-security-contract";
  src = (import ../lib/test-source.nix { inherit pkgs inputs; }) {
    root = ../..;
    fileset = pkgs.lib.fileset.unions [
      ./Main.btrc
      ./DoorBackpressure.btrc
      ./Mount.btrc
      ./Projection.btrc
      ../btrc.toml
      (pkgs.lib.fileset.fileFilter (file: file.hasExt "btrc" || file.hasExt "h" || file.name == "btrc.toml" || file.name == "btrc.lock") ../../src)
    ];
  };
  programs.btrdrive-security-contract = "tests/security/Main.btrc";
}
