{ nixpkgs, system }:
let
  evaluate = modules: (nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      ../nixos/native.nix
      { system.stateVersion = "26.11"; }
    ] ++ modules;
  }).config;
  disabled = evaluate [ ];
  enabled = mode: evaluate [
    { services.localllmNative = { enable = true; speculative = mode; }; }
  ];
  mtp = (enabled "mtp").systemd.services.localllm;
  dflash = (enabled "dflash").systemd.services.localllm;
  contains = nixpkgs.lib.hasInfix;
  draft = "/var/lib/localllm/models/86d2bbabf5c204843bde2294b57baec7594b0afb/dflash2";
in
assert !(disabled.systemd.services ? localllm);
assert dflash.serviceConfig.User == "localllm";
assert dflash.serviceConfig.DeviceAllow == [ "/dev/dri/by-path/pci-0000:03:00.0-render rw" ];
assert dflash.serviceConfig.IPAddressAllow == "localhost";
assert dflash.serviceConfig.IPAddressDeny == "any";
assert !(builtins.elem 8080 (enabled "dflash").networking.firewall.allowedTCPPorts);
assert contains "--host 127.0.0.1 --port 8080" dflash.script;
assert contains "/qwen4-35b-a3b --host" dflash.script;
assert contains "--max-num-seqs 1 --max-len 524288 --kv-cache int8" dflash.script;
assert contains "--prefix-cache-gb 2 --spec dflash --draft-model ${draft}" dflash.script;
assert builtins.elem draft dflash.unitConfig.RequiresMountsFor;
assert dflash.serviceConfig.Restart == "on-failure";
assert dflash.serviceConfig.RestartPreventExitStatus == [ 78 ];
assert builtins.match ".*open the B70 render node[^\n]*\n[[:blank:]]*exit 1\n.*" dflash.script != null;
assert contains "--prefix-cache-gb 2 --spec mtp" mtp.script;
assert !(contains "--draft-model" mtp.script);
assert !(builtins.elem draft mtp.unitConfig.RequiresMountsFor);
assert !(contains "--mmproj" dflash.script);
assert builtins.elem "localllm-inhibit-sleep.service" dflash.wants;
true
