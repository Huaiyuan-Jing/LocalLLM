{nixpkgs, system}: let
  evaluate = enable: (nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      ../nixos/swift.nix
      {
        system.stateVersion = "26.11";
        services.localllmSwift.enable = enable;
      }
    ];
  }).config;
  disabled = evaluate false;
  enabled = evaluate true;
  service = enabled.systemd.services.localllm;
  firewall = enabled.systemd.slices.localllm.sliceConfig;
  contains = s: nixpkgs.lib.hasInfix s service.script;
in
assert !(disabled.systemd.services ? localllm);
assert enabled.virtualisation.podman.enable;
assert service.serviceConfig.Slice == "localllm.slice";
assert firewall.IPAddressDeny == "any" && firewall.IPAddressAllow == "localhost";
assert !(builtins.elem 8080 enabled.networking.firewall.allowedTCPPorts);
assert contains "--cgroup-parent=localllm.slice";
assert contains "--host 127.0.0.1 --port 8080 --served-model-name qwen4-35b-a3b";
assert contains "--memory=16g --memory-swap=16g";
assert contains "XEN_PLE_RAM=0" && contains "GRIMOIRE_QWEN4_PLE_RAM=0";
assert contains "--context 524288 --kv-pool-tokens 524288 --slots 4";
assert contains "--pull=never" && contains "--cap-drop=ALL";
assert contains "id -u localllm";
assert contains "pci-0000:03:00.0-render" && contains "pci-0000:03:00.0-card";
assert contains "GRIMOIRE_QWEN4_GROUP=128";
assert contains "/swift:/models/qwen4-xen:ro";
assert contains "/draft:/models/Qwen4-35B-A3B-DFlash2-incoai:ro";
assert service.serviceConfig.RestartPreventExitStatus == [78];
assert builtins.elem "localllm-inhibit-sleep.service" service.wants;
true
