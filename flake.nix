{
  description = "Qwen4 on a single Arc Pro B70: offline NVIDIA-free NixOS inference";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/c555305170f8bdcc9d420912c04cdf3d6d61d08c";
    llama-src = {
      url = "github:ggml-org/llama.cpp/1579b02545274244eb159d204218d8dfab37baf0";
      flake = false;
    };
  };

  outputs =
    { nixpkgs, llama-src, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfreePredicate = package: nixpkgs.lib.getName package == "intel-oneapi-toolkit";
      };
      server =
        (pkgs.callPackage (llama-src + "/.devops/nix/package.nix") {
          llamaVersion = "1.1.1";
          useCuda = false;
          useRocm = false;
          useSycl = true;
          syclToolkit = pkgs.intel-oneapi-toolkit;
          useWebUi = false;
        }).overrideAttrs (old: {
          cmakeFlags = old.cmakeFlags ++ [ "-DGGML_SYCL_HOST_MEM_FALLBACK=OFF" ];
          cmakeBuildType = "Release";
        });
      packageModule =
        { lib, ... }:
        {
          services.localllm.package = lib.mkDefault server;
        };
    in
    {
      nixosModules = {
        default.imports = [ ./nixos packageModule ];
        desktop.imports = [ ./nixos/desktop.nix packageModule ];
        native = import ./nixos/native.nix;
      };

      packages.${system} = {
        default = server;
        fetch-model = pkgs.callPackage ./pkgs/fetch-model.nix { };
      };

      checks.${system} = {
        native-module =
          assert import ./tests/native-module.nix { inherit nixpkgs system; };
          pkgs.runCommand "localllm-native-module-contract" { } "touch $out";
        module =
          assert import ./tests/module.nix { inherit nixpkgs system; };
          pkgs.runCommand "localllm-module-contract" { } "touch $out";
        model = pkgs.runCommand "localllm-model-verification" { nativeBuildInputs = [ pkgs.python3 ]; } ''
          cd ${./.}
          python3 -B -m unittest discover -s tests
          touch "$out"
        '';
      };
    };
}
