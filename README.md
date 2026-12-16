# LocalLLM: Swift Qwen4 on Intel Arc Pro B70

`localllm.service` runs Swift-Qwen4-35B-A3B with GRIMOIRE v1.10.30 and
DFlash2. The OpenAI-compatible endpoint is `http://127.0.0.1:8080/v1`;
clients use `qwen4-35b-a3b`.

Four slots share a 524,288-token INT8-v4 KV pool. A single request can use
the entire pool. The g128 engine reads FP8 PLE tables from SSD, with prefix
caching disabled. The container has a 16 GiB host memory limit and no swap.
System Podman runs the engine as the `localllm` UID with read-only model
mounts. The service needs the B70 card and render nodes at `0000:03:00.0`.

## Desktop migration

The desktop imports a copy of `nixos/swift.nix` as
`~/Nixos-Setup/hosts/desktop/localllm-swift.nix`. Keep them identical.
Run these commands as the desktop user with the artifacts below in
`~/.local/share/localllm/swift-trial/`:

```sh
bash scripts/switch-swift.sh --check
bash scripts/switch-swift.sh
```

The first command checks both NixOS hosts, builds desktop and verifies the
staged files. The second requires sudo. It publishes the snapshots, imports
the image and tests the built generation on port 8080. After a successful
completion it makes the generation persistent, restarts the service and tests
again. **Only then does it delete the previous model, drafter, prefix and
compiler caches, and old engine image.** Nix store cleanup skips live paths,
including those held by older OS generations.

## Artifacts

Download the files listed in `models/swift.sha256` from these pinned snapshots:

| Directory | Hugging Face repository | Revision |
| --- | --- | --- |
| `swift/` | `davetha/Swift-Qwen4-35B-A3B-W4A16-FP8PLE-B70` | `72da2b6d386b2f36be18bb654ea19bb9359760d9` |
| `draft/` | `incoai/Qwen4-35B-A3B-DFlash2` | `c5a9152602aa9af9165e518f1df3aa09688217fe` |

Use `grimoire-b70-v1.10.30.tar.gz` from the
[GRIMOIRE release](https://github.com/doopeworld/GRIMOIRE/releases/tag/v1.10.30).
Its SHA-256 is `a38cda3214529ff16cf7b98a0c7a0c49ed501972a52c5d1bdf11272349e3387a`.

## NixOS installation

With this flake available as `inputs.localllm`:

```nix
imports = [ inputs.localllm.nixosModules.swift ];
services.localllmSwift.enable = true;
```

For a fresh install, verify `sha256sum -c /path/to/models/swift.sha256`
from the directory containing `swift/` and `draft/`. Publish each directory
under `/var/lib/localllm/models/<revision>/` as root-owned read-only files.
Load the verified archive with `sudo podman load -i grimoire-b70-v1.10.30.tar.gz`.
The module starts offline and requires image ID
`94ae0bb51d51a98854aca2420e84f4bd3baa6d5ab7dbc38bbeba2d0251ffd4a2`.

After activation, check for `swift128-stagewin`, `dflash2`, four slots and
the B70 PCI address in the model listing. Verify an actual completion:

```sh
ss -ltn 'sport = :8080'
curl -fsS http://127.0.0.1:8080/v1/models
curl -fsS http://127.0.0.1:8080/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"qwen4-35b-a3b","messages":[{"role":"user","content":"Answer only with the value of 37 + 28."}],"temperature":0,"max_tokens":512}'
sudo podman stats --no-stream localllm-swift
journalctl -b -u localllm.service -n 40 --no-pager
```
