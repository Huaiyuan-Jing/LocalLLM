# LocalLLM on desktop: Intel Arc native text service

`localllm.service` serves Qwen4-35B-A3B on one Arc Pro B70 at
`http://127.0.0.1:8080/v1`, under the same model name `qwen4-35b-a3b`.
The service is text-only. It runs the checksum-pinned upstream
`intel-arc-inference-server` 1.5.4 Linux release with one slot, a fixed 524,288
token window, INT8 KV, DFlash2, and 2 GiB of RAM prefix cache. The host Level Zero
driver is used; no container daemon is required. The installed service may not
download weights and is restricted to loopback and the B70 render node.

On the desktop host, import `inputs.localllm.nixosModules.native`. To keep a
configuration-level rollback, import `inputs.localllm.nixosModules.default`
as well (not `.desktop`, which enables the llama.cpp unit by default):

```nix
services.localllmNative = {
  enable = true;
  speculative = "dflash";
};
services.localllm = {
  enable = !config.services.localllmNative.enable;
  inhibitSleep = true;
};
```

Pin a published commit in the host flake using the archive URL described in
the [main README](../README.md#integrate-with-nixos-setup).

## Models and activation

Stage and verify all files from Hugging Face
`urakozz/Qwen4-35B-A3B-W4A16-g64-AutoRound-GPTQ` at revision
`75250730d420e2bfe6abe0e311fd7f9ee3ec60ce` (43.27 GB including PLE).
Before switching, publish the verified snapshot as root-owned, read-only files
under `/var/lib/localllm/models/75250730d420e2bfe6abe0e311fd7f9ee3ec60ce/qwen4-35b-a3b`.
Use a temporary directory on that filesystem and rename it into place after
checking the downloaded file hashes. Do not edit a live model directory.
Keep the old GGUF and projector for rollback.

Publish the draft snapshot described below as well. On the desktop, evaluate
the flake, then use the usual NixOS test and switch
workflow in a maintenance window. Verify `/health`, `/v1/models`, and a real
completion, and check that only loopback listens on port 8080:

```sh
nix flake check --no-build
sudo nixos-rebuild test --flake .#desktop
curl --fail http://127.0.0.1:8080/health
curl --fail http://127.0.0.1:8080/v1/models
curl --fail http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  --data '{"model":"qwen4-35b-a3b","messages":[{"role":"user","content":"Reply with READY."}],"max_tokens":16,"reasoning_effort":"off"}'
ss -ltn '( sport = :8080 )'
```

If a targeted trial installed `/run/systemd/system/localllm.service.d/50-intel-native.conf`,
remove that **specific** drop-in before activating the declarative generation,
then run `sudo systemctl daemon-reload`. Do not remove other overrides. The
runtime drop-in is lost on reboot; the NixOS generation is the persistent
configuration.

## DFlash2 and rollback

Desktop selects `services.localllmNative.speculative = "dflash"`. That mode
expects a separately verified snapshot from
`urakozz/Qwen4-35B-A3B-DFlash2-W4A16-g64-AutoRound` at revision
`86d2bbabf5c204843bde2294b57baec7594b0afb`, under
`/var/lib/localllm/models/86d2bbabf5c204843bde2294b57baec7594b0afb/dflash2`.
Use `"mtp"` to keep the same native server without the separate draft model.
Do not run both inference backends on the B70 at once.

The single-B70 container pilot compared MTP and DFlash2 with identical cold
prompts and 512 output tokens, three requests per depth. DFlash2 median decode
was 334.0 / 272.9 / 238.2 / 212.3 / 199.5 tok/s at 2K / 8K / 32K / 128K /
508,122 input tokens, versus 229.7 / 214.9 / 208.6 / 193.8 / 188.5 with MTP.
Both recovered all 45 reference codes. These were container measurements with
prefix caching disabled, not a test of the installed native build or DFlash2's
warm-cache and restart behavior.

Roll back declaratively by setting `services.localllmNative.enable = false` in
`hosts/desktop/default.nix` and switching again, or switch to the retained
previous generation. For the targeted trial only, removing the named drop-in
and reloading and restarting `localllm.service` restores the underlying unit.
