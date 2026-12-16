{config, lib, pkgs, ...}: let
  cfg = config.services.localllmSwift;
  model = "/var/lib/localllm/models/72da2b6d386b2f36be18bb654ea19bb9359760d9/swift";
  draft = "/var/lib/localllm/models/c5a9152602aa9af9165e518f1df3aa09688217fe/draft";
  image = "94ae0bb51d51a98854aca2420e84f4bd3baa6d5ab7dbc38bbeba2d0251ffd4a2";
  pci = "/dev/dri/by-path/pci-0000:03:00.0";
  podman = "${config.virtualisation.podman.package}/bin/podman";
  name = "localllm-swift";
in {
  options.services.localllmSwift.enable = lib.mkEnableOption "Swift Qwen4 on a single Arc Pro B70";

  config = lib.mkIf cfg.enable {
    virtualisation.podman.enable = true;
    users.groups.localllm = {};
    users.users.localllm = {
      isSystemUser = true;
      group = "localllm";
    };

    # Put the payload in this slice too: Podman normally creates a separate scope.
    systemd.slices.localllm.sliceConfig = {
      IPAddressDeny = "any";
      IPAddressAllow = "localhost";
    };
    systemd.services.localllm = {
      description = "LocalLLM Swift Qwen4-35B-A3B (GRIMOIRE 1.10.30, B70)";
      wantedBy = ["multi-user.target"];
      wants = ["localllm-inhibit-sleep.service"];
      after = ["local-fs.target"];
      unitConfig.RequiresMountsFor = [model draft "/var/lib/containers/storage"];
      startLimitIntervalSec = 0;
      environment.PODMAN_SYSTEMD_UNIT = "%n";
      path = [pkgs.coreutils];
      script = ''
        if [[ ! -r ${model}/config.json || ! -r ${model}/model.safetensors.index.json ||
              ! -r ${model}/tokenizer.json || ! -r ${draft}/config.json ||
              ! -r ${draft}/model.safetensors ]]; then
          echo "Missing pinned Swift or DFlash2 snapshot" >&2
          exit 78
        fi
        if ! ${podman} image exists ${image}; then
          echo "Load the pinned GRIMOIRE v1.10.30 image into system Podman first" >&2
          exit 78
        fi
        # Resolve at each start: PCI addresses contain colons, which --device parses
        # as delimiters, and card/render numbers can change after a reboot.
        card=$(readlink -f ${pci}-card)
        render=$(readlink -f ${pci}-render)
        if [[ ! -c $card || ! -c $render ]]; then
          echo "B70 not ready; retrying" >&2
          exit 1
        fi
        exec ${podman} run --pull=never --rm --replace --name=${name} --init \
          --stop-timeout=60 --cgroup-parent=localllm.slice \
          --user "$(id -u localllm):$(id -g localllm)" --cap-drop=ALL \
          --security-opt=no-new-privileges --env HOME=/tmp \
          --device "$card" --device "$render" \
          --group-add "$(stat -c %g "$card")" --group-add "$(stat -c %g "$render")" \
          --memory=16g --memory-swap=16g --shm-size=128m --network=host \
          -v ${model}:/models/qwen4-xen:ro \
          -v ${draft}:/models/Qwen4-35B-A3B-DFlash2-incoai:ro \
          -e GRIMOIRE_QWEN4=1 -e GRIMOIRE_QWEN4_MODE=one -e GRIMOIRE_QWEN4_GROUP=128 \
          -e XEN_PLE_RAM=0 -e GRIMOIRE_QWEN4_PLE_RAM=0 -e XEN_PLE_DIR=/models/qwen4-xen \
          -e UR_L0_USM_RESIDENT=0x001 -e ZE_AFFINITY_MASK=0 \
          ${image} server --host 127.0.0.1 --port 8080 --served-model-name qwen4-35b-a3b \
          --context 524288 --kv-pool-tokens 524288 --slots 4 --prefix-cache 0
      '';
      serviceConfig = {
        Type = "exec";
        Slice = "localllm.slice";
        Delegate = true;
        ExecStop = "-${podman} stop --ignore --time=60 ${name}";
        TimeoutStopSec = "90s";
        Restart = "on-failure";
        RestartSec = "10s";
        RestartSteps = 5;
        RestartMaxDelaySec = "2min";
        RestartPreventExitStatus = [78];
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
