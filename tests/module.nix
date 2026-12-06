{ nixpkgs, system }:
let
  pkgs = import nixpkgs { inherit system; };
  modulePath = ../nixos;
  model = builtins.fromJSON (builtins.readFile ../models/qwen4-ud-iq4-xs.json);
  testServer = pkgs.writeShellScriptBin "llama-server" "exit 0";
  evaluate =
    modules:
    (nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        modulePath
        { system.stateVersion = "26.11"; }
      ]
      ++ modules;
    }).config;
  disabled = evaluate [ ];
  enabled = evaluate [
    {
      services.localllm = {
        enable = true;
        package = testServer;
      };
    }
  ];
  desktop =
    (nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        (modulePath + "/desktop.nix")
        {
          system.stateVersion = "26.11";
          services.localllm.package = testServer;
        }
      ];
    }).config;
  unit = enabled.systemd.services.localllm;
  directory = "/var/lib/localllm/models/85a51187d937d87d799be9a10fa30732ee31432c";
  expectedRender = "/dev/dri/by-path/pci-0000:03:00.0-render";
  contains = pkgs.lib.hasInfix;
  has = builtins.elem;
  expect = name: passed: if passed then true else throw "LocalLLM contract: ${name}";
in
assert expect "disabled unless explicitly enabled" (!builtins.hasAttr "localllm" disabled.systemd.services);
assert expect "the server is started by the system, not the desktop login" (has "multi-user.target" unit.wantedBy);
assert expect "loopback-only and no firewall port"
  (
    contains "--host 127.0.0.1 " unit.script
    && unit.serviceConfig.IPAddressAllow == "localhost"
    && unit.serviceConfig.IPAddressDeny == "any"
    && !has 8080 enabled.networking.firewall.allowedTCPPorts
  );
assert expect "512K q8/q8 in a single slot"
  (contains "-c 524288 -np 1 " unit.script && contains "-ctk q8_0 -ctv q8_0 " unit.script);
assert expect "switching conversations uses a 2 GiB host cache without context checkpoints"
  (contains "--cache-ram 2048 --ctx-checkpoints 0 " unit.script);
assert expect "the model is loaded offline from the selected revision"
  (contains "-m ${directory}/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf " unit.script
    && !contains " -hf " unit.script);
assert expect "the pinned projector is checked and loaded offline on the B70"
  (contains "stat -Lc %s -- ${directory}/mmproj-F16.gguf" unit.script
    && contains "--mmproj ${directory}/mmproj-F16.gguf --mmproj-device SYCL0 " unit.script
    && !contains "--no-mmproj" unit.script);
assert expect "one B70; do not shrink or spill the requested configuration"
  (unit.serviceConfig.DeviceAllow == [ "${expectedRender} rw" ]
    && contains "--device SYCL0 " unit.script && contains "--fit off " unit.script);
assert expect "owned by a dedicated user, not the logged-in desktop user"
  (
    unit.serviceConfig.User == "localllm"
    && enabled.users.users.localllm.isSystemUser
    && has "render" enabled.users.users.localllm.extraGroups
  );
assert expect "failure recovery has backoff and permanent configuration failures do not restart"
  (unit.serviceConfig.Restart == "on-failure" && unit.serviceConfig.RestartMaxDelaySec == "2min"
    && unit.serviceConfig.RestartPreventExitStatus == [ 78 ]);
assert expect "generic service does not change sleep; desktop explicitly opts in"
  (!builtins.hasAttr "localllm-inhibit-sleep" enabled.systemd.services
    && has "localllm-inhibit-sleep.service" desktop.systemd.services.localllm.wants
    && has "localllm.service" desktop.systemd.services.localllm-inhibit-sleep.partOf);
assert expect "the complete pinned manifest has two hashed shards and a hashed projector"
  (builtins.length model.files == 3
    && builtins.any (item: item.path == "mmproj-F16.gguf" && item.size == 899283200) model.files
    && builtins.all (item:
    builtins.match "[0-9a-f]{64}" item.sha256 != null && item.size > 0
  ) model.files);
true
