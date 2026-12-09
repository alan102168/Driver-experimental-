# Backend contract test coverage — December 2026

The portable fake backend validates the experimental C ABI without claiming to
implement a GPU driver or execute Vulkan/Metal work.

## Covered behavior

- ABI version and operation-table size validation.
- Required function-pointer validation.
- Device creation and capability fixture retrieval.
- Buffer and image allocation validation, including clearing output handles on
  failure in the fake implementation.
- Queue submission returns before completion; submissions begin pending.
- Deterministic timeout while a submission remains pending.
- Explicit completion and monotonically increasing per-queue sequence numbers.
- Device-loss status propagation from a submission wait.
- Resource lifetime accounting for buffers, images, queues, and submissions.
- Device teardown asserts that all child resources have been released.
- Invalid submit arguments do not produce a submission handle.

## CI

The Ubuntu portable job compiles and runs the test with strict C11 warnings,
then repeats it with AddressSanitizer and UndefinedBehaviorSanitizer. The
macOS 26 jobs separately build the pinned upstream Metal component and Rust
translator and run the applicable upstream host tests.

## Important limits

This is a deterministic fake backend. It does not schedule GPU commands, prove
thread safety, validate cross-queue synchronization, test real device-loss
recovery, or exercise the user's RTX 3050. The ABI prototype remains separate
from the production NVMTL plugin. A passing test is evidence of contract-test
behavior only, not hardware acceleration or driver readiness.
