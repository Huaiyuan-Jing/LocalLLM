# LocalLLM: Qwen4 with DFlash2 on Intel Arc

`localllm.service` serves Qwen4-35B-A3B on one Arc Pro B70 at
`http://127.0.0.1:8080/v1`, under the same model name `qwen4-35b-a3b`.
The service is text-only. It runs the checksum-pinned upstream
`intel-arc-inference-server` 1.9.1 Linux release with two requests at once (so a
short request such as a chat title does not wait for a long answer), a fixed
524,288-token window, INT8 KV, DFlash2, and a 4 GiB RAM prefix cache. The two
requests share one KV page pool, and either may grow to the full window. Prefix-cache
entries are also kept on disk under `/var/cache/localllm/prefix` (at most
64 GiB, oldest first), so a conversation evicted from RAM or from before a
restart comes back from disk instead of a full prefill. `--prefix-split-last`
makes a chat client's next turn a cache hit where it diverges, even when the
client drops the previous reasoning. The host Level Zero
driver is used; no container daemon is required. The installed service may not
download weights and is restricted to loopback and the B70 render node. Its pinned
host memory (the embedding and the prefix cache) is locked against swap
(`LimitMEMLOCK=infinity`).

Chat requests default to a reasoning budget of 8,192 tokens. Set
`reasoning_effort` to `off` (or `none`) for a direct answer without thinking.

## NixOS integration

Pin this repository in the host's `flake.nix` (replace `<commit>` with a published commit):

```nix
inputs.localllm.url = "tarball+https://codeload.github.com/Huaiyuan-Jing/LocalLLM/tar.gz/<commit>";
```

In the desktop host module, with `inputs` available:

```nix
imports = [ inputs.localllm.nixosModules.native ];
services.localllmNative.enable = true;
```

The host needs a working Intel Level Zero driver and the B70 render node
`/dev/dri/by-path/pci-0000:03:00.0-render`.

## Models and activation

Stage and verify all files from Hugging Face
`urakozz/Qwen4-35B-A3B-W4A16-g64-AutoRound-GPTQ` at revision
`75250730d420e2bfe6abe0e311fd7f9ee3ec60ce` (43.27 GB including PLE).
Before switching, publish the verified snapshot as root-owned, read-only files
under `/var/lib/localllm/models/75250730d420e2bfe6abe0e311fd7f9ee3ec60ce/qwen4-35b-a3b`.
Use a temporary directory on that filesystem and rename it into place after
checking the downloaded file hashes. Do not edit a live model directory.

Stage and verify the draft snapshot
`urakozz/Qwen4-35B-A3B-DFlash2-W4A16-g64-AutoRound` at revision
`05fc7491dd1ab70dc90ae0e1e43dbf068bf935e4` (399 MB, the long-context drafter of 1.9.1), then publish it the same
way under
`/var/lib/localllm/models/05fc7491dd1ab70dc90ae0e1e43dbf068bf935e4/dflash2`.

From the host configuration, test the generation in a maintenance window.
Verify `/health`, `/v1/models`, and an actual completion. Check that only
loopback listens on port 8080 and that the journal confirms DFlash2:

```sh
nix flake check --no-build
sudo nixos-rebuild test --flake .#desktop
curl --fail http://127.0.0.1:8080/health
curl --fail http://127.0.0.1:8080/v1/models
curl --fail http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  --data '{"model":"qwen4-35b-a3b","messages":[{"role":"user","content":"Reply with READY."}],"max_tokens":16,"reasoning_effort":"off"}'
ss -ltn '( sport = :8080 )'
journalctl -b -u localllm.service --no-pager | grep -F 'speculative decoding dflash'
```

Once verified, run `sudo nixos-rebuild switch --flake .#desktop` to make
the tested configuration persistent.

## DFlash2 measurements

In a single-B70 container pilot (engine 1.5, the earlier drafter) with prefix caching disabled, median decode
was 334.0 / 272.9 / 238.2 / 212.3 / 199.5 tok/s at 2K / 8K / 32K / 128K /
508,122 input tokens. All 15 requests produced 512 tokens each and recovered
all 45 reference codes.
