{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.localllm;
  model = builtins.fromJSON (builtins.readFile ../models/qwen4-ud-iq4-xs.json);
  artifactPath = item: "${cfg.modelDirectory}/${builtins.baseNameOf item.path}";
  projector = lib.findFirst (item: item.path == "mmproj-F16.gguf")
    (throw "LocalLLM manifest is missing mmproj-F16.gguf") model.files;
  server = lib.getExe' cfg.package "llama-server";
  args = [
    "--host" "127.0.0.1" "--port" (toString cfg.port)
    "--alias" "qwen4-35b-a3b"
    "-m" (artifactPath (builtins.head model.files))
    "--device" "SYCL0" "--split-mode" "none" "-ngl" "999" "--fit" "off"
    "-c" "524288" "-np" "1" "-fa" "on" "-ctk" "q8_0" "-ctv" "q8_0"
    "-b" "256" "-ub" "128"
    "--load-mode" "mmap" "--lazy-mode" "on" "-ot" "per_layer_token_embd=CPU"
    "--mmproj" (artifactPath projector) "--mmproj-device" "SYCL0"
    "--spec-type" "none"
    "--cache-ram" "2048" "--ctx-checkpoints" "0"
    "--no-context-shift" "--no-webui"
  ];
in
{
  options.services.localllm = {
    enable = lib.mkEnableOption "the single-B70 Qwen4 inference server";
    package = lib.mkOption {
      type = lib.types.package;
      description = "llama.cpp build with the SYCL backend and Qwen4 support.";
    };
    modelDirectory = lib.mkOption {
      type = lib.types.strMatching "/.*";
      default = "/var/lib/localllm/models/${model.revision}";
      description = "Absolute directory containing the verified GGUF shards and vision projector.";
    };
    port = lib.mkOption {
      type = lib.types.port;
      default = 8080;
      description = "Loopback-only TCP port.";
    };
    renderDevice = lib.mkOption {
      type = lib.types.strMatching "/dev/dri/by-path/pci-[0-9a-f:.]+-render";
      default = "/dev/dri/by-path/pci-0000:03:00.0-render";
      description = "Stable PCI render node of the Arc Pro B70.";
    };
    inhibitSleep = lib.mkEnableOption "a sleep inhibitor while the inference service is active";
  };

  config = lib.mkIf cfg.enable {
    users.groups.localllm = { };
    users.users.localllm = {
      isSystemUser = true;
      group = "localllm";
      extraGroups = [ "render" ];
    };

    systemd.tmpfiles.rules = [
      "d /var/lib/localllm 0755 root root -"
      "d /var/lib/localllm/models 0755 root root -"
    ];

    systemd.services.localllm = {
      description = "LocalLLM Qwen4-35B-A3B (Arc Pro B70)";
      wantedBy = [ "multi-user.target" ];
      wants = lib.optional cfg.inhibitSleep "localllm-inhibit-sleep.service";
      startLimitIntervalSec = 0;
      unitConfig.RequiresMountsFor = [ cfg.modelDirectory ];
      environment = {
        ONEAPI_DEVICE_SELECTOR = "level_zero:0";
        ZES_ENABLE_SYSMAN = "1";
        GGML_SYCL_SPARSE_FA = "1";
        GGML_SYCL_BMG_VRAM_CHECK = "1";
        GGML_SYCL_USM_SYSTEM = "0";
        XDG_CACHE_HOME = "/var/cache/localllm";
      };
      script = ''
        ${lib.concatMapStringsSep "\n" (item: ''
          if ! size="$(${pkgs.coreutils}/bin/stat -Lc %s -- ${lib.escapeShellArg (artifactPath item)})" \
            || [ "$size" != ${toString item.size} ] || ! [ -r ${lib.escapeShellArg (artifactPath item)} ]; then
            printf '%s\n' ${lib.escapeShellArg "Missing, unreadable, or incomplete GGUF: ${artifactPath item}. Run fetch-model first."} >&2
            exit 78
          fi
        '') model.files}
        if ! [ -c ${lib.escapeShellArg cfg.renderDevice} ] || ! [ -w ${lib.escapeShellArg cfg.renderDevice} ]; then
          printf '%s\n' ${lib.escapeShellArg "B70 render device not ready or writable: ${cfg.renderDevice}"} >&2
          exit 1
        fi
        exec ${server} ${lib.escapeShellArgs args}
      '';
      serviceConfig = {
        Type = "exec";
        User = "localllm";
        Group = "localllm";
        Restart = "on-failure";
        RestartSec = "10s";
        RestartSteps = 5;
        RestartMaxDelaySec = "2min";
        RestartPreventExitStatus = [ 78 ];
        TimeoutStopSec = "45s";
        CacheDirectory = "localllm";
        DevicePolicy = "closed";
        DeviceAllow = [ "${cfg.renderDevice} rw" ];
        IPAddressDeny = "any";
        IPAddressAllow = "localhost";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        Nice = 5;
      };
    };

    systemd.services.localllm-inhibit-sleep = lib.mkIf cfg.inhibitSleep {
      description = "Keep desktop awake while LocalLLM is active";
      after = [ "localllm.service" "systemd-logind.service" ];
      bindsTo = [ "localllm.service" ];
      partOf = [ "localllm.service" ];
      serviceConfig = {
        Type = "exec";
        ExecStart = "${pkgs.systemd}/bin/systemd-inhibit --what=sleep --mode=block --who=LocalLLM --why=Inference-server-active ${pkgs.coreutils}/bin/sleep infinity";
        Restart = "on-failure";
        RestartSec = "10s";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
      };
    };
  };
}
