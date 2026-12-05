# Bounded prompt cache on desktop

Reduce the time to first token when alternating between a few conversations. Keep the 524,288-token context, one B70 slot, `q8_0` K/V, NVMe-backed n-grams, no MTP, and existing network exposure.

## Approaches

- Leaving `--cache-ram 0` limits memory use but can mean a full prefill when switching back to a conversation.
- Adding a second inference slot changes the context and VRAM tradeoff. It does not fit this change.
- Use `--cache-ram 2048` to keep reusable prompt states in a 2 GiB host cache without adding a slot. This is the selected approach, conditional on the benchmark.

The client still sends the full history. Entries are process-local, may be evicted, and do not persist across a restart. A prompt state larger than the budget is not cached. There is no guarantee that two near-512K conversations will fit.

Test with two distinct conversations on the current binary and production settings, comparing zero cache with 2 GiB. Proceed only if the cached run retrieves the expected answer for both conversations, reuses at least 90% of each resumed prompt, and cuts both resumed first-token latencies by at least half without a memory failure. Persist the tested setting in LocalLLM and keep the host repository integration to the immutable input pin.
