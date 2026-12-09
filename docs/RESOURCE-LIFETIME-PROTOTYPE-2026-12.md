# Resource lifetime prototype — December 2026

## Purpose

This prototype adds a host-side resource registry for the next backend contract
step: keep buffers alive while asynchronous submissions may still reference
them. It is deliberately separate from the production Metal/NVK path.

## API

The header `core/nvmtl_resource_lifetime.h` provides:

- registration of nonzero resource IDs and allocation sizes;
- overflow-safe range validation using subtraction rather than offset + length;
- retain/release operations for submission references;
- transactional multi-resource retain, with rollback if any ID is invalid;
- logical destruction that blocks new submissions but defers slot reclamation
  until outstanding submission references reach zero.

A submission owner stores the resource IDs it retained. When that submission
reaches a terminal state (completed or failed/device-lost), it releases those
same IDs exactly once.

## Test

The standalone test is `core/tests/test_resource_lifetime.c`. From the
repository root, compile and run it with:

```sh
cc -std=c11 -Wall -Wextra -Werror -pedantic \
  core/tests/test_resource_lifetime.c -o /tmp/test_resource_lifetime
/tmp/test_resource_lifetime
```

Expected output:

```text
resource lifetime: PASS (rollback, range, deferred destroy)
```

## Important limits

- The registry is not thread-safe. Callers must serialize access with the
  backend's device/queue synchronization.
- It does not allocate GPU memory, translate handles, submit Vulkan commands,
  or wait for a real GPU fence.
- The caller must release each retained reference exactly once on every
  terminal submission path, including device loss and cancellation.
- The current prototype uses caller-provided fixed storage and does not define
  cross-queue dependencies, command-stream-to-resource resolution, or Metal
  object ownership.
- Passing this host test does not prove RTX 3050 compatibility, Metal
  acceleration, performance, or production readiness.

The next step is to connect parsed command references to this registry in a
transactional preflight stage, then test cancellation and device-loss cleanup
before any NVK adapter integration.
