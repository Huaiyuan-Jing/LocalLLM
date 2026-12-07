{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.localllmNative;
  version = "1.5.4";
  modelDir = "/var/lib/localllm/models/75250730d420e2bfe6abe0e311fd7f9ee3ec60ce/qwen4-35b-a3b";
  draftDir = "/var/lib/localllm/models/86d2bbabf5c204843bde2294b57baec7594b0afb/dflash2";
  render = "/dev/dri/by-path/pci-0000:03:00.0-render";
  server = pkgs.stdenvNoCC.mkDerivation {
    pname = "intel-arc-inference-server";
    inherit version;
    src = pkgs.fetchurl {
      url = "https://github.com/urakozz/intel-arc-inference-server/releases/download/v${version}/intel-inference-server-${version}-linux-x86_64.tar.gz";
      hash = "sha256-jnl3OPF0JizJx+zRk2z9G/NXr/9hlAj/56gJqgbpOSk=";
    };
    nativeBuildInputs = [pkgs.autoPatchelfHook];
    buildInputs = [pkgs.level-zero pkgs.openssl];
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -r bin lib kernels LICENSE SOURCE LICENSING.md THIRD-PARTY-NOTICES "$out"
      runHook postInstall
    '';
    meta.mainProgram = "b70-serve";
  };
  args =
    [
      modelDir
      "--host" "127.0.0.1"
      "--port" "8080"
      "--parallel" "1"
      "--max-num-seqs" "1"
      "--max-len" "524288"
      "--kv-cache" "int8"
      "--reasoning-budget" "0"
      "--prefix-cache-gb" "2"
      "--spec" cfg.speculative
    ]
    ++ lib.optionals (cfg.speculative == "dflash") ["--draft-model" draftDir];
in {
  options.services.localllmNative = {
    enable = lib.mkEnableOption "the desktop's text-only Intel Arc inference service";
    speculative = lib.mkOption {
      type = lib.types.enum ["mtp" "dflash"];
      default = "mtp";
      description = "Speculative decoder. DFlash2 additionally requires the pinned draft snapshot.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [{
      assertion = !(lib.attrByPath ["services" "localllm" "enable"] false config);
      message = "The native and llama.cpp LocalLLM profiles cannot run together.";
    }];

    users.groups.localllm = {};
    users.users.localllm = {
      isSystemUser = true;
      group = "localllm";
      extraGroups = ["render"];
    };

    systemd.services.localllm = {
      description = "LocalLLM Qwen4-35B-A3B (B70 native ${version})";
      wantedBy = ["multi-user.target"];
      wants = ["localllm-inhibit-sleep.service"];
      startLimitIntervalSec = 0;
      unitConfig.RequiresMountsFor = [modelDir] ++ lib.optional (cfg.speculative == "dflash") draftDir;
      environment = {
        LD_LIBRARY_PATH = "/run/opengl-driver/lib";
        HF_HUB_OFFLINE = "1";
        XDG_CACHE_HOME = "/var/cache/localllm";
      };
      script = ''
        if [[ ! -r ${modelDir}/config.json || ! -r ${modelDir}/model.safetensors.index.json \
              || ! -r ${modelDir}/tokenizer.json || ! -d ${modelDir}/ple-int8 ]]; then
          echo 'Pinned Qwen4 snapshot unavailable; see the LocalLLM desktop runbook.' >&2
          exit 78
        fi
        ${lib.optionalString (cfg.speculative == "dflash") ''
          if [[ ! -r ${draftDir}/config.json || ! -r ${draftDir}/model.safetensors ]]; then
            echo 'Pinned DFlash2 draft snapshot unavailable.' >&2
            exit 78
          fi
        ''}
        if [[ ! -c ${render} || ! -w ${render} ]]; then
          echo 'Cannot open the B70 render node yet; retrying startup.' >&2
          exit 1
        fi
        exec ${lib.getExe server} ${lib.escapeShellArgs args}
      '';
      serviceConfig = {
        Type = "exec";
        User = "localllm";
        Group = "localllm";
        Restart = "on-failure";
        RestartSec = "10s";
        RestartSteps = 5;
        RestartMaxDelaySec = "2min";
        RestartPreventExitStatus = [78];
        TimeoutStopSec = "45s";
        CacheDirectory = "localllm";
        DevicePolicy = "closed";
        DeviceAllow = ["${render} rw"];
        IPAddressDeny = "any";
        IPAddressAllow = "localhost";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        Nice = 5;
      };
    };

    systemd.services.localllm-inhibit-sleep = {
      description = "Keep desktop awake while LocalLLM is active";
      after = ["localllm.service"];
      bindsTo = ["localllm.service"];
      partOf = ["localllm.service"];
      serviceConfig = {
        Type = "exec";
        ExecStart = "${pkgs.systemd}/bin/systemd-inhibit --what=sleep --mode=block --who=LocalLLM --why=Inference-server-active ${pkgs.coreutils}/bin/sleep infinity";
        Restart = "on-failure";
        RestartSec = "10s";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
      };
    };
  };
}
