#include "../nvmtl_resource_lifetime.h"

#include <assert.h>
#include <stdio.h>

int main(void)
{
    nvmtl_resource_entry storage[4];
    nvmtl_resource_registry registry;
    const uint64_t submission_ids[] = { 11, 11, 22 };
    const uint64_t rollback_ids[] = { 33, 999 };
    size_t retained = 123;

    nvmtl_resource_registry_init(&registry, storage, 4);

    assert(nvmtl_resource_register(&registry, 11, 4096) ==
           NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry, 22, 1024) ==
           NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry, 11, 64) ==
           NVMTL_RESOURCE_ALREADY_EXISTS);

    assert(nvmtl_resource_validate_range(&registry, 11, 0, 4096) ==
           NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_validate_range(&registry, 11, 4090, 16) ==
           NVMTL_RESOURCE_BAD_RANGE);

    /* A failed multi-resource retain must roll back earlier retains. */
    assert(nvmtl_resource_register(&registry, 33, 512) ==
           NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_retain_many(
               &registry, rollback_ids, 2, &retained) ==
           NVMTL_RESOURCE_NOT_FOUND);
    assert(retained == 0);
    assert(nvmtl_resource_destroy(&registry, 33) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry, 33, 512) ==
           NVMTL_RESOURCE_OK);

    /* Duplicate IDs represent multiple references in one submission. */
    retained = 0;
    assert(nvmtl_resource_retain_many(
               &registry, submission_ids, 3, &retained) ==
           NVMTL_RESOURCE_OK);
    assert(retained == 3);
    assert(nvmtl_resource_destroy(&registry, 11) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_retain(&registry, 11) ==
           NVMTL_RESOURCE_NOT_FOUND);

    /* Logical destroy is deferred until the last submission releases it. */
    assert(nvmtl_resource_release_many(
               &registry, submission_ids, 3) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry, 11, 8192) ==
           NVMTL_RESOURCE_OK);

    /* Destroy without outstanding submissions frees the slot immediately. */
    assert(nvmtl_resource_destroy(&registry, 22) == NVMTL_RESOURCE_OK);
    assert(nvmtl_resource_register(&registry, 22, 2048) ==
           NVMTL_RESOURCE_OK);

    puts("resource lifetime: PASS (rollback, range, deferred destroy)");
    return 0;
}
