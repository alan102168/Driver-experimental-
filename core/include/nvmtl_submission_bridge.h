#ifndef NVMTL_SUBMISSION_BRIDGE_H
#define NVMTL_SUBMISSION_BRIDGE_H

/*
 * Host-side bridge prototype: validated command stream -> live resource refs.
 * No GPU submission. Caller serializes access to registry and keeps ids storage
 * alive until nvmtl_submission_bridge_complete() is called.
 */
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "nvmtl_command_stream.h"
#include "nvmtl_resource_lifetime.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef enum nvmtl_submission_bridge_status {
    NVMTL_BRIDGE_OK = 0,
    NVMTL_BRIDGE_INVALID_ARGUMENT,
    NVMTL_BRIDGE_BAD_STREAM,
    NVMTL_BRIDGE_RESOURCE_ERROR,
    NVMTL_BRIDGE_CAPACITY
} nvmtl_submission_bridge_status;

/*
 * Validates framing, verifies every referenced resource/range, then retains
 * every reference transactionally. Duplicate IDs are intentional: COPY may
 * reference the same resource twice and each use is retained independently.
 */
static inline nvmtl_submission_bridge_status
nvmtl_submission_bridge_prepare(
    nvmtl_resource_registry *registry,
    const void *stream_bytes,
    size_t stream_size,
    uint64_t *retained_ids,
    size_t retained_capacity,
    size_t *retained_count)
{
    const uint8_t *bytes = (const uint8_t *)stream_bytes;
    size_t cursor = NVMTL_CMD_STREAM_HEADER_SIZE;
    size_t needed = 0, out = 0;
    uint32_t count, i;
    nvmtl_resource_status rs;

    if (retained_count) *retained_count = 0;
    if (!registry || !stream_bytes || !retained_ids || !retained_count)
        return NVMTL_BRIDGE_INVALID_ARGUMENT;
    if (retained_capacity > SIZE_MAX / sizeof(*retained_ids))
        return NVMTL_BRIDGE_INVALID_ARGUMENT;

    /*
     * Make every failure leave the caller's output array deterministic.
     * In particular, unused slots must not retain stale IDs from a prior call.
     */
    if (retained_capacity)
        memset(retained_ids, 0, retained_capacity * sizeof(*retained_ids));

    if (nvmtl_cmd_stream_validate(stream_bytes, stream_size) !=
        NVMTL_CMD_STREAM_VALID)
        return NVMTL_BRIDGE_BAD_STREAM;

    count = nvmtl_cmd_read_u32(bytes + 12);
    for (i = 0; i < count; ++i) {
        uint16_t op = nvmtl_cmd_read_u16(bytes + cursor);
        needed += (op == NVMTL_CMD_COPY_BUFFER) ? 2u : 1u;
        cursor += nvmtl_cmd_read_u32(bytes + cursor + 4);
    }
    if (needed > retained_capacity)
        return NVMTL_BRIDGE_CAPACITY;

    cursor = NVMTL_CMD_STREAM_HEADER_SIZE;
    for (i = 0; i < count; ++i) {
        uint16_t op = nvmtl_cmd_read_u16(bytes + cursor);
        uint64_t a = nvmtl_cmd_read_u64(bytes + cursor + 8);
        uint64_t off_a = nvmtl_cmd_read_u64(bytes + cursor + 16);
        uint64_t amount;
        if (op == NVMTL_CMD_FILL_BUFFER) {
            amount = nvmtl_cmd_read_u64(bytes + cursor + 24);
            rs = nvmtl_resource_validate_range(registry, a, off_a, amount);
            if (rs != NVMTL_RESOURCE_OK) {
                if (needed) memset(retained_ids, 0, needed * sizeof(*retained_ids));
                return NVMTL_BRIDGE_RESOURCE_ERROR;
            }
            retained_ids[out++] = a;
        } else {
            uint64_t b = nvmtl_cmd_read_u64(bytes + cursor + 24);
            uint64_t off_b = nvmtl_cmd_read_u64(bytes + cursor + 32);
            amount = nvmtl_cmd_read_u64(bytes + cursor + 40);
            rs = nvmtl_resource_validate_range(registry, a, off_a, amount);
            if (rs != NVMTL_RESOURCE_OK) {
                if (needed) memset(retained_ids, 0, needed * sizeof(*retained_ids));
                return NVMTL_BRIDGE_RESOURCE_ERROR;
            }
            rs = nvmtl_resource_validate_range(registry, b, off_b, amount);
            if (rs != NVMTL_RESOURCE_OK) {
                if (needed) memset(retained_ids, 0, needed * sizeof(*retained_ids));
                return NVMTL_BRIDGE_RESOURCE_ERROR;
            }
            retained_ids[out++] = a;
            retained_ids[out++] = b;
        }
        cursor += nvmtl_cmd_read_u32(bytes + cursor + 4);
    }

    rs = nvmtl_resource_retain_many(registry, retained_ids, out,
                                    retained_count);
    if (rs != NVMTL_RESOURCE_OK) {
        if (out) memset(retained_ids, 0, out * sizeof(*retained_ids));
        *retained_count = 0;
        return NVMTL_BRIDGE_RESOURCE_ERROR;
    }
    return NVMTL_BRIDGE_OK;
}

/* Call only after the backend confirms completion or failure of the submission. */
static inline nvmtl_submission_bridge_status
nvmtl_submission_bridge_complete(
    nvmtl_resource_registry *registry,
    const uint64_t *retained_ids,
    size_t retained_count)
{
    if (!registry || (!retained_ids && retained_count != 0))
        return NVMTL_BRIDGE_INVALID_ARGUMENT;
    return nvmtl_resource_release_many(registry, retained_ids, retained_count)
        == NVMTL_RESOURCE_OK ? NVMTL_BRIDGE_OK : NVMTL_BRIDGE_RESOURCE_ERROR;
}

#ifdef __cplusplus
}
#endif
#endif
