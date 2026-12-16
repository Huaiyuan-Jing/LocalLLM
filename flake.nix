{
  description = "Swift Qwen4 with GRIMOIRE and DFlash2 on one Intel Arc Pro B70";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/c555305170f8bdcc9d420912c04cdf3d6d61d08c";

  outputs =
    { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
    in
    {
      nixosModules.swift = import ./nixos/swift.nix;

      checks.${system} = {
        swift-module =
          assert import ./tests/swift-module.nix { inherit nixpkgs system; };
          pkgs.runCommand "localllm-swift-module-contract" { } "touch $out";
      };
    };
}
