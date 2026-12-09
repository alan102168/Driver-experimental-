#ifndef NVMTL_COMMAND_STREAM_H
#define NVMTL_COMMAND_STREAM_H

#include <stddef.h>
#include <stdint.h>

/*
 * Portable, little-endian command-stream wire format prototype.
 *
 * This is an additive experiment. It does not change ABI v1 and does not
 * define resource creation, resource retention, queue synchronization,
 * presentation, or GPU completion. A backend must validate resource IDs and
 * bounds against live resources before translating any command.
 */

#define NVMTL_CMD_STREAM_MAGIC 0x4c544d4eu /* bytes: "NMTL" */
#define NVMTL_CMD_STREAM_VERSION 1u
#define NVMTL_CMD_STREAM_HEADER_SIZE 24u
#define NVMTL_CMD_RECORD_HEADER_SIZE 8u
#define NVMTL_CMD_FILL_BUFFER 1u
#define NVMTL_CMD_COPY_BUFFER 2u
#define NVMTL_CMD_FILL_BUFFER_SIZE 40u
#define NVMTL_CMD_COPY_BUFFER_SIZE 48u

typedef enum nvmtl_cmd_stream_status {
    NVMTL_CMD_STREAM_VALID = 0,
    NVMTL_CMD_STREAM_INVALID_ARGUMENT = 1,
    NVMTL_CMD_STREAM_BAD_HEADER = 2,
    NVMTL_CMD_STREAM_BAD_RECORD = 3,
    NVMTL_CMD_STREAM_UNSUPPORTED_OPCODE = 4,
    NVMTL_CMD_STREAM_OVERFLOW = 5
} nvmtl_cmd_stream_status;

static inline uint16_t nvmtl_cmd_read_u16(const uint8_t *p)
{
    return (uint16_t)((uint16_t)p[0] | ((uint16_t)p[1] << 8));
}

static inline uint32_t nvmtl_cmd_read_u32(const uint8_t *p)
{
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline uint64_t nvmtl_cmd_read_u64(const uint8_t *p)
{
    return (uint64_t)nvmtl_cmd_read_u32(p) |
           ((uint64_t)nvmtl_cmd_read_u32(p + 4) << 32);
}

static inline int nvmtl_cmd_add_u64_overflows(uint64_t a, uint64_t b)
{
    return b > UINT64_MAX - a;
}

/*
 * Validate framing and arithmetic before any backend side effects.
 * Resource existence, actual buffer sizes, aliasing policy, and permissions
 * remain backend checks. The caller must pass the exact available byte count.
 */
static inline nvmtl_cmd_stream_status
nvmtl_cmd_stream_validate(const void *bytes, size_t available_bytes)
{
    const uint8_t *p = (const uint8_t *)bytes;
    uint32_t total_size, command_count;
    size_t cursor;
    uint32_t i;

    if (!bytes) return NVMTL_CMD_STREAM_INVALID_ARGUMENT;
    if (available_bytes < NVMTL_CMD_STREAM_HEADER_SIZE)
        return NVMTL_CMD_STREAM_BAD_HEADER;

    if (nvmtl_cmd_read_u32(p) != NVMTL_CMD_STREAM_MAGIC ||
        nvmtl_cmd_read_u16(p + 4) != NVMTL_CMD_STREAM_VERSION ||
        nvmtl_cmd_read_u16(p + 6) != NVMTL_CMD_STREAM_HEADER_SIZE ||
        nvmtl_cmd_read_u32(p + 16) != 0 ||
        nvmtl_cmd_read_u32(p + 20) != 0)
        return NVMTL_CMD_STREAM_BAD_HEADER;

    total_size = nvmtl_cmd_read_u32(p + 8);
    command_count = nvmtl_cmd_read_u32(p + 12);
    if (total_size < NVMTL_CMD_STREAM_HEADER_SIZE ||
        (size_t)total_size != available_bytes)
        return NVMTL_CMD_STREAM_BAD_HEADER;

    cursor = NVMTL_CMD_STREAM_HEADER_SIZE;
    for (i = 0; i < command_count; ++i) {
        uint16_t opcode, flags;
        uint32_t record_size;
        uint64_t resource_a, offset_a, amount;

        if (cursor > available_bytes ||
            available_bytes - cursor < NVMTL_CMD_RECORD_HEADER_SIZE)
            return NVMTL_CMD_STREAM_BAD_RECORD;

        opcode = nvmtl_cmd_read_u16(p + cursor);
        flags = nvmtl_cmd_read_u16(p + cursor + 2);
        record_size = nvmtl_cmd_read_u32(p + cursor + 4);
        if (flags != 0 || record_size < NVMTL_CMD_RECORD_HEADER_SIZE ||
            (size_t)record_size > available_bytes - cursor)
            return NVMTL_CMD_STREAM_BAD_RECORD;

        if (opcode == NVMTL_CMD_FILL_BUFFER) {
            if (record_size != NVMTL_CMD_FILL_BUFFER_SIZE)
                return NVMTL_CMD_STREAM_BAD_RECORD;
            resource_a = nvmtl_cmd_read_u64(p + cursor + 8);
            offset_a = nvmtl_cmd_read_u64(p + cursor + 16);
            amount = nvmtl_cmd_read_u64(p + cursor + 24);
            if (resource_a == 0 || amount == 0)
                return NVMTL_CMD_STREAM_BAD_RECORD;
            if (nvmtl_cmd_add_u64_overflows(offset_a, amount))
                return NVMTL_CMD_STREAM_OVERFLOW;
            if (nvmtl_cmd_read_u32(p + cursor + 36) != 0)
                return NVMTL_CMD_STREAM_BAD_RECORD;
        } else if (opcode == NVMTL_CMD_COPY_BUFFER) {
            uint64_t resource_b, offset_b;
            if (record_size != NVMTL_CMD_COPY_BUFFER_SIZE)
                return NVMTL_CMD_STREAM_BAD_RECORD;
            resource_a = nvmtl_cmd_read_u64(p + cursor + 8);
            offset_a = nvmtl_cmd_read_u64(p + cursor + 16);
            resource_b = nvmtl_cmd_read_u64(p + cursor + 24);
            offset_b = nvmtl_cmd_read_u64(p + cursor + 32);
            amount = nvmtl_cmd_read_u64(p + cursor + 40);
            if (resource_a == 0 || resource_b == 0 || amount == 0)
                return NVMTL_CMD_STREAM_BAD_RECORD;
            if (nvmtl_cmd_add_u64_overflows(offset_a, amount) ||
                nvmtl_cmd_add_u64_overflows(offset_b, amount))
                return NVMTL_CMD_STREAM_OVERFLOW;
        } else {
            return NVMTL_CMD_STREAM_UNSUPPORTED_OPCODE;
        }

        cursor += (size_t)record_size;
    }

    return cursor == available_bytes
        ? NVMTL_CMD_STREAM_VALID : NVMTL_CMD_STREAM_BAD_RECORD;
}

#endif
