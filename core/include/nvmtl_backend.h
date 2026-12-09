#ifndef NVMTL_BACKEND_H
#define NVMTL_BACKEND_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define NVMTL_BACKEND_ABI_VERSION 1u

typedef struct nvmtl_backend_device nvmtl_backend_device;
typedef struct nvmtl_backend_queue nvmtl_backend_queue;
typedef struct nvmtl_backend_buffer nvmtl_backend_buffer;
typedef struct nvmtl_backend_image nvmtl_backend_image;
typedef struct nvmtl_backend_submission nvmtl_backend_submission;

typedef enum nvmtl_backend_status {
    NVMTL_BACKEND_OK = 0,
    NVMTL_BACKEND_INVALID_ARGUMENT = 1,
    NVMTL_BACKEND_UNSUPPORTED = 2,
    NVMTL_BACKEND_OUT_OF_MEMORY = 3,
    NVMTL_BACKEND_DEVICE_LOST = 4,
    NVMTL_BACKEND_TIMEOUT = 5,
    NVMTL_BACKEND_INTERNAL_ERROR = 6
} nvmtl_backend_status;

typedef struct nvmtl_backend_device_desc {
    uint32_t struct_size;
    uint32_t abi_version;
    uint32_t flags;
    uint32_t reserved;
} nvmtl_backend_device_desc;

typedef struct nvmtl_backend_caps {
    uint32_t struct_size;
    uint32_t abi_version;
    uint32_t pci_vendor_id;
    uint32_t pci_device_id;
    uint64_t dedicated_video_memory_bytes;
    uint64_t feature_flags;
} nvmtl_backend_caps;

typedef struct nvmtl_backend_buffer_desc {
    uint32_t struct_size;
    uint32_t usage_flags;
    uint64_t size_bytes;
    uint64_t alignment_bytes;
} nvmtl_backend_buffer_desc;

/*
 * Backend command bytes are private to the selected backend adapter. They are
 * never Metal objects or pointers to caller-owned memory. The adapter consumes
 * the payload synchronously during queue_submit; GPU completion is represented
 * separately by the returned submission handle.
 */
typedef struct nvmtl_backend_image_desc {
    uint32_t struct_size;
    uint32_t width;
    uint32_t height;
    uint32_t depth;
    uint32_t mip_levels;
    uint32_t array_layers;
    uint32_t format;
    uint32_t usage_flags;
} nvmtl_backend_image_desc;

/*
 * Handle and synchronization contract:
 * - create/submit functions set a supplied output handle to NULL before doing
 *   work; on success they return a live handle, and on failure no handle.
 * - device_destroy is called only after all buffers, images, queues and
 *   submissions created from that device have been destroyed.
 * - queue_destroy is called only after all submissions created from that
 *   queue have been destroyed.
 * - queue_submit consumes/copies all command bytes before returning. The
 *   caller may reuse its payload immediately after the call.
 * - submission_wait returns OK only after completion, TIMEOUT if the wait
 *   expires first, and DEVICE_LOST when execution can no longer be trusted.
 * - submission_destroy releases the submission handle; it is not a substitute
 *   for waiting for completion or retaining resources used by the GPU.
 *
 * This v1 contract does not yet define cross-queue synchronization or general
 * thread safety. Callers must externally serialize operations on a given
 * handle until a later ABI version defines stronger guarantees.
 */
typedef struct nvmtl_backend_ops {
    uint32_t struct_size;
    uint32_t abi_version;
    nvmtl_backend_status (*device_create)(const nvmtl_backend_device_desc *, nvmtl_backend_device **);
    void (*device_destroy)(nvmtl_backend_device *);
    nvmtl_backend_status (*device_query_caps)(nvmtl_backend_device *, nvmtl_backend_caps *);
    nvmtl_backend_status (*buffer_create)(nvmtl_backend_device *, const nvmtl_backend_buffer_desc *, nvmtl_backend_buffer **);
    void (*buffer_destroy)(nvmtl_backend_device *, nvmtl_backend_buffer *);
    nvmtl_backend_status (*image_create)(nvmtl_backend_device *, const nvmtl_backend_image_desc *, nvmtl_backend_image **);
    void (*image_destroy)(nvmtl_backend_device *, nvmtl_backend_image *);
    nvmtl_backend_status (*queue_create)(nvmtl_backend_device *, nvmtl_backend_queue **);
    void (*queue_destroy)(nvmtl_backend_queue *);
    nvmtl_backend_status (*queue_submit)(nvmtl_backend_queue *, const void *, size_t, nvmtl_backend_submission **);
    nvmtl_backend_status (*submission_wait)(nvmtl_backend_submission *, uint64_t timeout_ns);
    void (*submission_destroy)(nvmtl_backend_submission *);
    nvmtl_backend_status (*device_last_error)(nvmtl_backend_device *, char *, size_t);
} nvmtl_backend_ops;

static inline nvmtl_backend_status
nvmtl_backend_validate_ops(const nvmtl_backend_ops *ops)
{
    if (!ops) return NVMTL_BACKEND_INVALID_ARGUMENT;
    if (ops->abi_version != NVMTL_BACKEND_ABI_VERSION) return NVMTL_BACKEND_UNSUPPORTED;
    if (ops->struct_size < sizeof(nvmtl_backend_ops)) return NVMTL_BACKEND_UNSUPPORTED;
    if (!ops->device_create || !ops->device_destroy || !ops->device_query_caps ||
        !ops->buffer_create || !ops->buffer_destroy || !ops->image_create ||
        !ops->image_destroy || !ops->queue_create ||
        !ops->queue_destroy || !ops->queue_submit || !ops->submission_wait ||
        !ops->submission_destroy || !ops->device_last_error)
        return NVMTL_BACKEND_UNSUPPORTED;
    return NVMTL_BACKEND_OK;
}

#ifdef __cplusplus
}
#endif
#endif
