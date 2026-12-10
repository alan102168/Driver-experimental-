#include "../include/nvmtl_submission_bridge.h"

#include <assert.h>
#include <stdio.h>
#include <string.h>

static void put16(uint8_t *p, uint16_t v) { p[0]=(uint8_t)v; p[1]=(uint8_t)(v>>8); }
static void put32(uint8_t *p, uint32_t v) {
    p[0]=(uint8_t)v; p[1]=(uint8_t)(v>>8); p[2]=(uint8_t)(v>>16); p[3]=(uint8_t)(v>>24);
}
static void put64(uint8_t *p, uint64_t v) {
    put32(p,(uint32_t)v); put32(p+4,(uint32_t)(v>>32));
}
static void make_copy(uint8_t *p, uint64_t src, uint64_t dst, uint64_t size) {
    memset(p,0,72);
    put32(p,NVMTL_CMD_STREAM_MAGIC); put16(p+4,NVMTL_CMD_STREAM_VERSION);
    put16(p+6,NVMTL_CMD_STREAM_HEADER_SIZE); put32(p+8,72); put32(p+12,1);
    put16(p+24,NVMTL_CMD_COPY_BUFFER); put32(p+28,NVMTL_CMD_COPY_BUFFER_SIZE);
    put64(p+32,src); put64(p+40,8); put64(p+48,dst); put64(p+56,16); put64(p+64,size);
}

int main(void) {
    nvmtl_resource_entry slots[4];
    nvmtl_resource_registry registry;
    uint8_t stream[72];
    uint64_t refs[2] = {0,0};
    size_t ref_count = 99;

    nvmtl_resource_registry_init(&registry, slots, 4);
    assert(nvmtl_resource_register(&registry, 101, 256) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry, 202, 256) == NVMTL_RESOURCE_OK);

    make_copy(stream,101,202,64);
    assert(nvmtl_submission_bridge_prepare(&registry,stream,sizeof(stream),
        refs,2,&ref_count) == NVMTL_BRIDGE_OK);
    assert(ref_count == 2);
    assert(nvmtl_resource_find(&registry,101,0)->submission_refs == 1);
    assert(nvmtl_resource_find(&registry,202,0)->submission_refs == 1);

    /* Destroy is deferred while a submission owns references. */
    assert(nvmtl_resource_destroy(&registry,101) == NVMTL_RESOURCE_OK);
    assert(nvmtl_submission_bridge_complete(&registry,refs,ref_count) == NVMTL_BRIDGE_OK);
    assert(nvmtl_resource_find(&registry,101,1) == NULL);

    /* A late range failure clears IDs decoded earlier in the same stream. */
    assert(nvmtl_resource_register(&registry,101,256) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_destroy(&registry,202) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry,202,32) == NVMTL_RESOURCE_OK);
    make_copy(stream,101,202,64);
    refs[0] = UINT64_C(0xaaaaaaaaaaaaaaaa);
    refs[1] = UINT64_C(0xbbbbbbbbbbbbbbbb);
    ref_count = 77;
    assert(nvmtl_submission_bridge_prepare(&registry,stream,sizeof(stream),
        refs,2,&ref_count) == NVMTL_BRIDGE_RESOURCE_ERROR);
    assert(ref_count == 0);
    assert(refs[0] == 0 && refs[1] == 0);
    assert(nvmtl_resource_find(&registry,101,0)->submission_refs == 0);

    /* Capacity is checked before writing output or retaining anything. */
    assert(nvmtl_resource_destroy(&registry,101) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_destroy(&registry,202) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry,101,256) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry,202,256) == NVMTL_RESOURCE_OK);
    make_copy(stream,101,202,64);
    assert(nvmtl_submission_bridge_prepare(&registry,stream,sizeof(stream),
        refs,1,&ref_count) == NVMTL_BRIDGE_CAPACITY);
    assert(ref_count == 0);
    assert(nvmtl_resource_find(&registry,101,0)->submission_refs == 0);

    puts("submission bridge: PASS (decode, bounds, retain, deferred release)");
    return 0;
}
