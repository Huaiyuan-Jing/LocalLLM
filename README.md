# LocalLLM on NixOS Desktop

For the optional **native, text-only DFlash2 service**, use
[`nixosModules.native` and the native desktop runbook](docs/desktop-native.md).
The configuration below describes the **llama.cpp** profile, which supports
image input and is retained as a rollback option.

One Arc Pro B70 serves `Qwen4-35B-A3B` at `127.0.0.1:8080/v1`: Unsloth
`UD-IQ4_XS`, 524,288 tokens including output, one slot, `q8_0` K/V and indexer.
The n-gram table is mapped from NVMe on demand. Main weights and active KV
target the B70. The pinned F16 projector also runs on the B70 and enables
OpenAI-compatible image input via `image_url` (inline base64 data URLs work).
The API address and model alias are unchanged; MTP remains disabled.

The server can store up to 2 GiB of reusable prompt states in host RAM
(`--cache-ram 2048`) to reduce prefill when switching between conversations.
Clients still send full message history. Old entries can be evicted, states
larger than the budget are skipped, and a service restart clears the cache.
The 512K inference context limit does not change.

## Build and verify

```sh
nix flake check path:.
nix build 'path:.#default'
ONEAPI_DEVICE_SELECTOR=level_zero:0 ./result/bin/llama-server --list-devices
```

Use `path:.` in this checkout because it uses Git's SHA-256 object format,
which the Nix 2.35 Git fetcher cannot read. Keep weights outside the checkout.

The pinned SYCL build uses Intel oneAPI; the toolkit's license allowance is
limited to this flake's package set. On HYJING Desktop it uses the existing
Level Zero driver from `Nixos-Setup`. Confirm `SYCL0` is the B70 at
`0000:03:00.0`; do not infer this from the current `renderD` number. If PCIe still
negotiates Gen1 ×1 under load, expect slow cold loading and fix the link before
judging throughput. Desktop graphics and inference share the card until display
rendering is moved to the AMD GPU.

The automated checks cover the evaluated NixOS unit and the checksum verifier;
they do not allocate GPU memory or download a checkpoint.

## Prepare the model before first start

Run the download as your normal user. It may be resumed with the same staging
directory and downloads the two listed GGUF shards and the F16 vision
projector, about 33 GB total. It verifies every SHA-256 hash; an invalid existing file is not
overwritten. If a `.part` file fails verification, move it aside before retrying.

```sh
revision=85a51187d937d87d799be9a10fa30732ee31432c
stage="$HOME/.cache/localllm/$revision"
nix run 'path:.#fetch-model' -- "$stage"
```

Publish onto the model filesystem under a versioned, read-only path. Do not
replace a directory already in use; verify it instead. The incoming directory
keeps a partial copy from becoming the active model.

```sh
root=/var/lib/localllm/models
sudo install -d -m 0755 "$root" &&
incoming=$(sudo mktemp -d "$root/.incoming.XXXXXX") &&
sudo install -m 0444 -- "$stage"/*.gguf "$incoming/" &&
sudo chmod 0755 "$incoming" &&
nix run 'path:.#fetch-model' -- "$incoming" --verify-only &&
sudo mv -T --update=none-fail -- "$incoming" "$root/$revision"
```

Keep the previous version when updating to preserve rollback; remove the separate
user staging copy only after confirming the installed model. At boot the service
checks readability and byte counts, but does not rehash the checkpoint
or download anything.

For an existing text-only installation at this revision, stage and verify
`mmproj-F16.gguf` using the pinned URL, size and SHA-256 in
[`models/qwen4-ud-iq4-xs.json`](models/qwen4-ud-iq4-xs.json). Install just that
file in the existing model directory as root-owned and mode `0444` before
switching; do not replace the two installed shards. After switching, the
model's `input_modalities` at `/v1/models` should include `image`.

## Integrate with `Nixos-Setup`

Pin the archive of a published LocalLLM commit, not the branch name. This
bypasses the Git fetcher and the lock file checks the archive's unpacked hash.
The existing desktop configuration already receives flake `inputs`; Framework
needs no change.

```nix
# Nixos-Setup/flake.nix, inside inputs:
localllm.url = "tarball+https://codeload.github.com/Huaiyuan-Jing/LocalLLM/tar.gz/<full-published-commit>";

# Nixos-Setup/hosts/desktop/default.nix, inside imports:
inputs.localllm.nixosModules.desktop
```

`nixosModules.desktop` enables the unit and its systemd sleep inhibitor; it does
not modify swayidle, screen locking, or the firewall. To retain automatic
suspend, set `services.localllm.inhibitSleep = false` in the host using
`lib.mkForce false`. With the inhibitor enabled, normal manual suspend is also
blocked while the unit is active. Stop `localllm.service` first when you want
to suspend. Use `nixosModules.default` for opt-in on another host.

On the desktop, first update the host's `flake.lock`, evaluate it, then do a
temporary activation (requires sudo). Use the host repo's Jujutsu workflow.

```sh
nix flake lock
nix flake check --no-build
sudo nixos-rebuild test --flake .#desktop
```

After the checks below pass, use `sudo nixos-rebuild switch --flake .#desktop`
to keep it across reboots. If an activated generation needs reverting, use
`sudo nixos-rebuild switch --rollback` and retain its checkpoint on disk.

## Operate and accept

```sh
systemctl status localllm.service
journalctl -u localllm.service -b -f
curl --fail http://127.0.0.1:8080/health
curl --fail http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  --data '{"model":"qwen4-35b-a3b","messages":[{"role":"user","content":"Reply with READY."}],"max_tokens":64,"chat_template_kwargs":{"enable_thinking":false}}'
systemd-inhibit --list
```

1. The unit should be active without a user login. `/health` returns 503 while
   loading and 200 when ready; it is not a test of successful GPU generation.
2. Inspect the startup memory breakdown and `nvtop`: main model, KV/indexer and
   compute stay on B70; the CPU-mapped n-gram table is expected. Send actual
   32K, 128K, then nearly 512K prompts, leaving space for output, and check
   distant citations and retrieval. An allocated window is not a pass. Keep the
   1M/Q4-KV profile a separate manual experiment; do not run it alongside this
   service on the B70.
3. During a maintenance window, induce one process failure and confirm systemd
   recovers and `/health` goes ready again. For missing model shards, the unit
   intentionally fails without looping; stage the files and restart it manually.
4. After a reboot, verify readiness from SSH before logging into the desktop.
   With the inhibitor active, confirm the desktop's normal idle suspend is blocked
   while screen locking and monitor power-off still work. Sleep, driver hangs,
   maintenance and restarts are not transparent to in-flight requests.

For occasional remote access, use the existing SSH transport rather than opening
a port: `ssh -N -L 18080:127.0.0.1:8080 desktop`, then point clients at
`http://127.0.0.1:18080/v1`. The model server does not authenticate other local
users and is not intended to listen on the network.
