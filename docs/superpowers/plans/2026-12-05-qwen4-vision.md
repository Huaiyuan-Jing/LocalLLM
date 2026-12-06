# Qwen4 Vision Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans or superpowers:subagent-driven-development. Steps use checkboxes for tracking.

**Goal:** Enable tested PNG input on the existing desktop service.

**Architecture:** Ship the verified projector in the model manifest, pass it explicitly to SYCL0, and use the existing NixOS input pin for activation.

**Tech Stack:** llama.cpp SYCL, NixOS, systemd.

**Spec:** `docs/superpowers/specs/2026-12-05-qwen4-vision-design.md`

## Global Constraints

Keep the pinned Qwen4 revision, 512K Q8 K/V, single B70 slot, 2 GiB host prompt-cache budget, MTP off, and existing network exposure.

## Review Focus

- A missing, unreadable, or incorrectly sized projector must prevent startup before `llama-server` runs.
- The prior text API must remain available and image input must be announced by `/v1/models`.
- New downloads must verify all three artifacts. Existing installations should add only the projector, without replacing the shards.
- The final immutable host pin and running system must agree; TrueNAS keeps the same URL.
- The measured headroom is for the trial images, not a guarantee for larger image or video workloads.

### Task 1: Persist and activate the tested projector

- [ ] Assert the hashed manifest contains the projector and the generated unit uses its offline path on SYCL0; observe `nix build --offline --no-link 'path:.#checks.x86_64-linux.module'` fail.
- [ ] Extend the manifest, unit command and operator README; run `nix flake check --offline path:.` and review the result.
- [ ] Publish LocalLLM, update only its pinned archive in Nixos-Setup, evaluate both hosts and build desktop.
- [ ] Install the checksum-verified projector into the existing versioned directory before switching. Verify the active and boot system, live arguments, `/health`, and an image API request. Only publish the host pin after these checks.
