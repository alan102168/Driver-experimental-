#include "nvmtl_command_stream.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

static void put16(uint8_t *p, uint16_t v)
{
    p[0] = (uint8_t)v;
    p[1] = (uint8_t)(v >> 8);
}

static void put32(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)v;
    p[1] = (uint8_t)(v >> 8);
    p[2] = (uint8_t)(v >> 16);
    p[3] = (uint8_t)(v >> 24);
}

static void put64(uint8_t *p, uint64_t v)
{
    put32(p, (uint32_t)v);
    put32(p + 4, (uint32_t)(v >> 32));
}

static void header(uint8_t *p, uint32_t total, uint32_t count)
{
    memset(p, 0, total);
    put32(p, NVMTL_CMD_STREAM_MAGIC);
    put16(p + 4, NVMTL_CMD_STREAM_VERSION);
    put16(p + 6, NVMTL_CMD_STREAM_HEADER_SIZE);
    put32(p + 8, total);
    put32(p + 12, count);
}

static void fill_record(uint8_t *p, uint64_t id, uint64_t offset,
                        uint64_t size, uint32_t value)
{
    put16(p, NVMTL_CMD_FILL_BUFFER);
    put16(p + 2, 0);
    put32(p + 4, NVMTL_CMD_FILL_BUFFER_SIZE);
    put64(p + 8, id);
    put64(p + 16, offset);
    put64(p + 24, size);
    put32(p + 32, value);
    put32(p + 36, 0);
}

static void copy_record(uint8_t *p, uint64_t src, uint64_t src_offset,
                        uint64_t dst, uint64_t dst_offset, uint64_t size)
{
    put16(p, NVMTL_CMD_COPY_BUFFER);
    put16(p + 2, 0);
    put32(p + 4, NVMTL_CMD_COPY_BUFFER_SIZE);
    put64(p + 8, src);
    put64(p + 16, src_offset);
    put64(p + 24, dst);
    put64(p + 32, dst_offset);
    put64(p + 40, size);
}

int main(void)
{
    uint8_t bytes[80];

    assert(nvmtl_cmd_stream_validate(NULL, 0) ==
           NVMTL_CMD_STREAM_INVALID_ARGUMENT);
    assert(nvmtl_cmd_stream_validate(bytes, 0) ==
           NVMTL_CMD_STREAM_BAD_HEADER);

    header(bytes, 64, 1);
    fill_record(bytes + 24, 7, 16, 128, 0xa5);
    assert(nvmtl_cmd_stream_validate(bytes, 64) == NVMTL_CMD_STREAM_VALID);

    header(bytes, 72, 1);
    copy_record(bytes + 24, 7, 0, 9, 32, 256);
    assert(nvmtl_cmd_stream_validate(bytes, 72) == NVMTL_CMD_STREAM_VALID);

    /* Exact byte count and record count are both mandatory. */
    assert(nvmtl_cmd_stream_validate(bytes, 71) ==
           NVMTL_CMD_STREAM_BAD_HEADER);
    put32(bytes + 12, 2);
    assert(nvmtl_cmd_stream_validate(bytes, 72) ==
           NVMTL_CMD_STREAM_BAD_RECORD);

    header(bytes, 64, 1);
    fill_record(bytes + 24, 7, UINT64_MAX - 3, 8, 0);
    assert(nvmtl_cmd_stream_validate(bytes, 64) ==
           NVMTL_CMD_STREAM_OVERFLOW);

    header(bytes, 64, 1);
    fill_record(bytes + 24, 0, 0, 8, 0);
    assert(nvmtl_cmd_stream_validate(bytes, 64) ==
           NVMTL_CMD_STREAM_BAD_RECORD);

    header(bytes, 64, 1);
    fill_record(bytes + 24, 7, 0, 8, 0);
    put32(bytes + 60, 1); /* reserved word must be zero */
    assert(nvmtl_cmd_stream_validate(bytes, 64) ==
           NVMTL_CMD_STREAM_BAD_RECORD);

    header(bytes, 64, 1);
    put16(bytes + 24, 0x7fff);
    put32(bytes + 28, 40);
    assert(nvmtl_cmd_stream_validate(bytes, 64) ==
           NVMTL_CMD_STREAM_UNSUPPORTED_OPCODE);

    header(bytes, 65, 1);
    fill_record(bytes + 24, 7, 0, 8, 0);
    assert(nvmtl_cmd_stream_validate(bytes, 65) ==
           NVMTL_CMD_STREAM_BAD_RECORD);

    header(bytes, 64, 1);
    put16(bytes + 26, 1); /* nonzero record flags */
    put32(bytes + 28, 40);
    assert(nvmtl_cmd_stream_validate(bytes, 64) ==
           NVMTL_CMD_STREAM_BAD_RECORD);

    header(bytes, 64, 0);
    assert(nvmtl_cmd_stream_validate(bytes, 64) ==
           NVMTL_CMD_STREAM_BAD_RECORD);

    puts("command stream: PASS (framing, fill/copy, bounds, reserved, opcode)");
    return 0;
}
