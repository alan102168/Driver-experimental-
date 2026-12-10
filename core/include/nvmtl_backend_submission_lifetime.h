#ifndef NVMTL_BACKEND_SUBMISSION_LIFETIME_H
#define NVMTL_BACKEND_SUBMISSION_LIFETIME_H

/*
 * Experimental host-side integration of the typed command/resource bridge
 * with the generic backend submission lifecycle.
 *
 * This does not translate commands to Metal or submit GPU work itself. The
 * selected backend adapter must understand the supplied command-stream bytes.
 * Resource references remain retained across TIMEOUT and are released only
 * after a terminal completion result (OK or DEVICE_LOST), or after submit
 * fails before a live submission is returned.
 */
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include "nvmtl_backend.h"
#include "nvmtl_submission_bridge.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct nvmtl_backend_submission_lifetime {
    nvmtl_backend_submission *submission;
    nvmtl_resource_registry *registry;
    uint64_t *retained_ids;
    size_t retained_count;
    int resources_released;
} nvmtl_backend_submission_lifetime;

static inline void
nvmtl_backend_submission_lifetime_init(
    nvmtl_backend_submission_lifetime *lifetime)
{
    if (lifetime) memset(lifetime, 0, sizeof(*lifetime));
}

/*
 * Validate and retain all referenced resources before queue_submit. On a
 * submit error, roll back the retains. The retained_ids storage must remain
 * valid until wait reports a terminal result and destroy is called.
 */
static inline nvmtl_backend_status
nvmtl_backend_submit_command_stream(
    const nvmtl_backend_ops *ops,
    nvmtl_backend_queue *queue,
    nvmtl_resource_registry *registry,
    const void *stream_bytes,
    size_t stream_size,
    uint64_t *retained_ids,
    size_t retained_capacity,
    nvmtl_backend_submission_lifetime *lifetime)
{
    nvmtl_backend_status bs;
    nvmtl_submission_bridge_status bridge_status;
    size_t retained_count = 0;

    if (!lifetime || lifetime->submission || !ops || !queue || !registry ||
        !stream_bytes || !retained_ids)
        return NVMTL_BACKEND_INVALID_ARGUMENT;
    if (nvmtl_backend_validate_ops(ops) != NVMTL_BACKEND_OK)
        return NVMTL_BACKEND_UNSUPPORTED;

    bridge_status = nvmtl_submission_bridge_prepare(
        registry, stream_bytes, stream_size, retained_ids,
        retained_capacity, &retained_count);
    if (bridge_status != NVMTL_BRIDGE_OK)
        return bridge_status == NVMTL_BRIDGE_INVALID_ARGUMENT
            ? NVMTL_BACKEND_INVALID_ARGUMENT : NVMTL_BACKEND_UNSUPPORTED;

    lifetime->registry = registry;
    lifetime->retained_ids = retained_ids;
    lifetime->retained_count = retained_count;
    lifetime->resources_released = 0;

    bs = ops->queue_submit(queue, stream_bytes, stream_size,
                           &lifetime->submission);
    if (bs != NVMTL_BACKEND_OK || !lifetime->submission) {
        nvmtl_submission_bridge_status release_status =
            nvmtl_submission_bridge_complete(registry, retained_ids,
                                             retained_count);
        lifetime->submission = NULL;
        lifetime->registry = NULL;
        lifetime->retained_ids = NULL;
        lifetime->retained_count = 0;
        lifetime->resources_released = 1;
        if (release_status != NVMTL_BRIDGE_OK)
            return NVMTL_BACKEND_INTERNAL_ERROR;
        return bs == NVMTL_BACKEND_OK ? NVMTL_BACKEND_INTERNAL_ERROR : bs;
    }
    return NVMTL_BACKEND_OK;
}

/*
 * TIMEOUT is non-terminal: references remain held. OK and DEVICE_LOST are
 * terminal for this prototype and trigger exactly one release of references.
 */
static inline nvmtl_backend_status
nvmtl_backend_submission_lifetime_wait(
    const nvmtl_backend_ops *ops,
    nvmtl_backend_submission_lifetime *lifetime,
    uint64_t timeout_ns)
{
    nvmtl_backend_status bs;
    if (!ops || !lifetime || !lifetime->submission)
        return NVMTL_BACKEND_INVALID_ARGUMENT;

    bs = ops->submission_wait(lifetime->submission, timeout_ns);
    if (bs == NVMTL_BACKEND_OK || bs == NVMTL_BACKEND_DEVICE_LOST) {
        if (!lifetime->resources_released) {
            nvmtl_submission_bridge_status rs =
                nvmtl_submission_bridge_complete(
                    lifetime->registry, lifetime->retained_ids,
                    lifetime->retained_count);
            if (rs != NVMTL_BRIDGE_OK)
                return NVMTL_BACKEND_INTERNAL_ERROR;
            lifetime->resources_released = 1;
            lifetime->retained_count = 0;
        }
    }
    return bs;
}

/* Refuses to destroy a still-pending submission and leak GPU-visible refs. */
static inline nvmtl_backend_status
nvmtl_backend_submission_lifetime_destroy(
    const nvmtl_backend_ops *ops,
    nvmtl_backend_submission_lifetime *lifetime)
{
    if (!ops || !lifetime || !lifetime->submission)
        return NVMTL_BACKEND_INVALID_ARGUMENT;
    if (!lifetime->resources_released)
        return NVMTL_BACKEND_TIMEOUT;

    ops->submission_destroy(lifetime->submission);
    nvmtl_backend_submission_lifetime_init(lifetime);
    return NVMTL_BACKEND_OK;
}

#ifdef __cplusplus
}
#endif
#endif
