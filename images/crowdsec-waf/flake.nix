{
  description = "CrowdSec WAF updater image";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    { nixpkgs, flake-utils, ... }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        python = pkgs.python3.withPackages (ps: [ ps.pyyaml ]);
      in
      {
        devShells.default = pkgs.mkShellNoCC {
          packages = [ python ];
        };
        packages.image-tools = python;
        packages.rootfs-python = pkgs.python3Minimal;
        packages.default = python;
      }
    );
}
