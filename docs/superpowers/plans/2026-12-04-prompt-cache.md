# Bounded Prompt Cache Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Speed up switching between conversations with a 2 GiB host prompt cache.

**Architecture:** Compare the production command line with and without the cache on a temporary loopback port. On success, change the LocalLLM preset and deploy it through the existing immutable desktop input.

**Tech Stack:** llama.cpp SYCL 1.1.1, Python 3, NixOS, systemd.

**Spec:** `docs/superpowers/specs/2026-12-04-prompt-cache-design.md`

## Global Constraints

Keep the 524,288-token context, one B70 slot, `q8_0` K/V, NVMe-backed n-grams, no MTP, and existing network exposure.

## Review Focus

- Both resumed conversations must hit the cache, return the correct answer, and get a faster first token; the trial checks both A2 and B2.
- The B70 must still start with the full context and one slot; the trial and module contract check this.
- Host RAM use is bounded by policy, not unlimited; the module contract checks `2048` and the trial samples process anonymous RAM and swap.
- A conversation larger than the cache can miss without lowering the inference context; document that limitation rather than claiming all 512K prompts are cacheable.
- Switching the system must keep the service boot-enabled and loopback-only; inspect the built unit and verify health after activation.

### Task 1: Verify the preset, publish it, and switch desktop

**Files:** `nixos/default.nix`, `tests/module.nix`, `README.md`; `/home/hyjing/Nixos-Setup/flake.nix` and `flake.lock`.

- [ ] Run `bash /tmp/opencode/localllm-cache-switch.sh`. Require the A2 and B2 assertions and verify the server exits after the trial.
- [ ] Add a module contract that checks `contains "--cache-ram 2048 --ctx-checkpoints 0 " unit.script`. Run `nix build --offline --no-link 'path:.#checks.x86_64-linux.module'`; expect the new assertion to fail.
- [ ] Change only the cache budget from `0` to `2048` in the preset. Update the README to describe RAM use, eviction, and process-local lifetime.
- [ ] Run `nix flake check --offline path:.`; expect exit zero. Review the change and publish the LocalLLM commit whose archive is needed by the existing pin.
- [ ] Change only the desktop input's archive revision and run `nix flake update localllm`, `nix flake check --no-build`, and `nix build --no-link --print-out-paths '.#nixosConfigurations.desktop.config.system.build.toplevel'` in Nixos-Setup. Inspect the resulting unit script for the new cache flag.
- [ ] Switch the built desktop configuration with administrator approval. Match the active generation to the built one; check the running arguments, `/health`, and a chat completion. If activation fails, use the prior system generation and do not publish the host pin as deployed.
