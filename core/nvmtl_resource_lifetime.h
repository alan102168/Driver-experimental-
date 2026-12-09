#ifndef NVMTL_RESOURCE_LIFETIME_H
#define NVMTL_RESOURCE_LIFETIME_H

/*
 * Experimental resource-lifetime registry.
 * Host-side contract prototype only: no GPU allocation or scheduling.
 * Caller must serialize access (for example, with a backend device lock).
 * No internal locking or dynamic memory allocation is performed.
 */

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

#define NVMTL_RESOURCE_REGISTRY_VERSION 1u

typedef enum nvmtl_resource_status {
    NVMTL_RESOURCE_OK = 0,
    NVMTL_RESOURCE_INVALID_ARGUMENT,
    NVMTL_RESOURCE_NOT_FOUND,
    NVMTL_RESOURCE_ALREADY_EXISTS,
    NVMTL_RESOURCE_CAPACITY,
    NVMTL_RESOURCE_BAD_RANGE,
    NVMTL_RESOURCE_REFCOUNT_OVERFLOW
} nvmtl_resource_status;

typedef struct nvmtl_resource_entry {
    uint64_t id;
    uint64_t size;
    uint32_t submission_refs;
    uint8_t occupied;
    uint8_t destroy_pending;
    uint8_t reserved[2];
} nvmtl_resource_entry;

typedef struct nvmtl_resource_registry {
    nvmtl_resource_entry *entries;
    size_t capacity;
} nvmtl_resource_registry;

static inline void nvmtl_resource_registry_init(
    nvmtl_resource_registry *registry,
    nvmtl_resource_entry *storage,
    size_t capacity)
{
    if (!registry)
        return;
    registry->entries = storage;
    registry->capacity = capacity;
    if (storage && capacity)
        memset(storage, 0, capacity * sizeof(*storage));
}

static inline nvmtl_resource_entry *nvmtl_resource_find(
    nvmtl_resource_registry *registry, uint64_t id, int include_pending)
{
    size_t i;
    if (!registry || !registry->entries || id == 0)
        return NULL;
    for (i = 0; i < registry->capacity; ++i) {
        nvmtl_resource_entry *entry = &registry->entries[i];
        if (entry->occupied && entry->id == id &&
            (include_pending || !entry->destroy_pending))
            return entry;
    }
    return NULL;
}

static inline nvmtl_resource_status nvmtl_resource_register(
    nvmtl_resource_registry *registry, uint64_t id, uint64_t size)
{
    size_t i;
    if (!registry || !registry->entries || registry->capacity == 0 ||
        id == 0 || size == 0)
        return NVMTL_RESOURCE_INVALID_ARGUMENT;
    if (nvmtl_resource_find(registry, id, 1))
        return NVMTL_RESOURCE_ALREADY_EXISTS;
    for (i = 0; i < registry->capacity; ++i) {
        nvmtl_resource_entry *entry = &registry->entries[i];
        if (!entry->occupied) {
            memset(entry, 0, sizeof(*entry));
            entry->id = id;
            entry->size = size;
            entry->occupied = 1;
            return NVMTL_RESOURCE_OK;
        }
    }
    return NVMTL_RESOURCE_CAPACITY;
}

static inline nvmtl_resource_status nvmtl_resource_validate_range(
    nvmtl_resource_registry *registry,
    uint64_t id, uint64_t offset, uint64_t length)
{
    nvmtl_resource_entry *entry =
        nvmtl_resource_find(registry, id, 0);
    if (!entry)
        return NVMTL_RESOURCE_NOT_FOUND;
    if (offset > entry->size || length > entry->size - offset)
        return NVMTL_RESOURCE_BAD_RANGE;
    return NVMTL_RESOURCE_OK;
}

static inline nvmtl_resource_status nvmtl_resource_retain(
    nvmtl_resource_registry *registry, uint64_t id)
{
    nvmtl_resource_entry *entry =
        nvmtl_resource_find(registry, id, 0);
    if (!entry)
        return NVMTL_RESOURCE_NOT_FOUND;
    if (entry->submission_refs == UINT32_MAX)
        return NVMTL_RESOURCE_REFCOUNT_OVERFLOW;
    ++entry->submission_refs;
    return NVMTL_RESOURCE_OK;
}

static inline nvmtl_resource_status nvmtl_resource_release(
    nvmtl_resource_registry *registry, uint64_t id)
{
    nvmtl_resource_entry *entry =
        nvmtl_resource_find(registry, id, 1);
    if (!entry || entry->submission_refs == 0)
        return NVMTL_RESOURCE_NOT_FOUND;
    --entry->submission_refs;
    if (entry->destroy_pending && entry->submission_refs == 0)
        memset(entry, 0, sizeof(*entry));
    return NVMTL_RESOURCE_OK;
}

/* Retain all submission resources, rolling back completely on any failure. */
static inline nvmtl_resource_status nvmtl_resource_retain_many(
    nvmtl_resource_registry *registry,
    const uint64_t *ids,
    size_t count,
    size_t *retained_count)
{
    size_t i;
    if (retained_count)
        *retained_count = 0;
    if (!registry || (!ids && count != 0) || !retained_count)
        return NVMTL_RESOURCE_INVALID_ARGUMENT;

    for (i = 0; i < count; ++i) {
        nvmtl_resource_status status =
            nvmtl_resource_retain(registry, ids[i]);
        if (status != NVMTL_RESOURCE_OK) {
            while (i > 0) {
                --i;
                (void)nvmtl_resource_release(registry, ids[i]);
            }
            return status;
        }
    }
    *retained_count = count;
    return NVMTL_RESOURCE_OK;
}

/* Release the references held by one completed or failed submission. */
static inline nvmtl_resource_status nvmtl_resource_release_many(
    nvmtl_resource_registry *registry,
    const uint64_t *ids,
    size_t count)
{
    size_t i;
    if (!registry || (!ids && count != 0))
        return NVMTL_RESOURCE_INVALID_ARGUMENT;
    for (i = 0; i < count; ++i) {
        nvmtl_resource_status status =
            nvmtl_resource_release(registry, ids[i]);
        if (status != NVMTL_RESOURCE_OK)
            return status;
    }
    return NVMTL_RESOURCE_OK;
}

/* Destroy blocks new submissions; existing submissions retain the entry. */
static inline nvmtl_resource_status nvmtl_resource_destroy(
    nvmtl_resource_registry *registry, uint64_t id)
{
    nvmtl_resource_entry *entry =
        nvmtl_resource_find(registry, id, 0);
    if (!entry)
        return NVMTL_RESOURCE_NOT_FOUND;
    entry->destroy_pending = 1;
    if (entry->submission_refs == 0)
        memset(entry, 0, sizeof(*entry));
    return NVMTL_RESOURCE_OK;
}

#ifdef __cplusplus
}
#endif

#endif
