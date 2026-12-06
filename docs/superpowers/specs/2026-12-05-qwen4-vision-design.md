# Enable image input on the desktop B70

Use the pinned Qwen4 revision's `mmproj-F16.gguf` with the existing model and B70. A separate service would require another copy of the weights in memory; keeping the existing service text-only would not meet the request. Route both text and image through the existing loopback endpoint and Tailscale proxy.

Do not change the SYCL package, 524,288-token slot, Q8 K/V, host prompt cache, model alias, or networking. Keep the projector offline with the two model shards and verify its published digest before installation.

The temporary server on port 18083 passed a text response and two distinct PNG content checks, announced image support, and initialized a single 524,288-token slot. Minimum sampled B70 free VRAM was 3.89 GiB during the trial. This does not establish full-context, large-image, or video performance.
