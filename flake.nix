{
  description = "Qwen4 with DFlash2 on one Intel Arc Pro B70";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/c555305170f8bdcc9d420912c04cdf3d6d61d08c";

  outputs =
    { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
    in
    {
      nixosModules.native = import ./nixos/native.nix;

      checks.${system} = {
        native-module =
          assert import ./tests/native-module.nix { inherit nixpkgs system; };
          pkgs.runCommand "localllm-native-module-contract" { } "touch $out";
      };
    };
}
