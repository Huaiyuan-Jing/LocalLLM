{ nixpkgs, system }:
let
  evaluate = modules: (nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      ../nixos/native.nix
      { system.stateVersion = "26.11"; }
    ] ++ modules;
  });
  disabled = evaluate [ ];
  enabled = evaluate [
    { services.localllmNative.enable = true; }
  ];
  dflash = enabled.config.systemd.services.localllm;
  contains = nixpkgs.lib.hasInfix;
  main = "/var/lib/localllm/models/75250730d420e2bfe6abe0e311fd7f9ee3ec60ce/qwen4-35b-a3b";
  draft = "/var/lib/localllm/models/05fc7491dd1ab70dc90ae0e1e43dbf068bf935e4/dflash2";
in
assert !(disabled.config.systemd.services ? localllm);
assert contains "(B70 native 1.9.1)" dflash.description;
assert dflash.serviceConfig.User == "localllm";
assert dflash.serviceConfig.DeviceAllow == [ "/dev/dri/by-path/pci-0000:03:00.0-render rw" ];
assert dflash.serviceConfig.IPAddressAllow == "localhost";
assert dflash.serviceConfig.IPAddressDeny == "any";
assert !(builtins.elem 8080 enabled.config.networking.firewall.allowedTCPPorts);
assert contains "--host 127.0.0.1 --port 8080" dflash.script;
assert contains "/qwen4-35b-a3b --host" dflash.script;
assert contains "--parallel 1 --max-num-seqs 2 --max-len 524288 --kv-cache int8" dflash.script;
assert contains "--reasoning-budget 8192 " dflash.script;
assert contains "--prefix-split-last" dflash.script;
assert contains "--prefix-cache-gb 4 --prefix-cache-disk /var/cache/localllm/prefix --prefix-cache-disk-gb 64 --spec dflash --draft-model ${draft}" dflash.script;
assert dflash.serviceConfig.CacheDirectory == [ "localllm" "localllm/prefix" ];
assert !(enabled.options.services.localllmNative ? speculative);
assert dflash.unitConfig.RequiresMountsFor == [ main draft ];
assert dflash.serviceConfig.LimitMEMLOCK == "infinity";
assert dflash.serviceConfig.Restart == "on-failure";
assert dflash.serviceConfig.RestartPreventExitStatus == [ 78 ];
assert builtins.match ".*open the B70 render node[^\n]*\n[[:blank:]]*exit 1\n.*" dflash.script != null;
assert !(contains "--mmproj" dflash.script);
assert builtins.elem "localllm-inhibit-sleep.service" dflash.wants;
true
