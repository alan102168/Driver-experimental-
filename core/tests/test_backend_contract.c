#include "nvmtl_backend.h"
#include "nvmtl_backend_submission_lifetime.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef enum fake_submission_state {
    FAKE_PENDING = 0,
    FAKE_COMPLETE = 1,
    FAKE_DEVICE_LOST = 2
} fake_submission_state;

struct nvmtl_backend_device {
    unsigned live_buffers;
    unsigned live_images;
    unsigned live_queues;
    unsigned live_submissions;
};
struct nvmtl_backend_queue {
    nvmtl_backend_device *device;
    uint64_t submitted;
    uint64_t completed;
    unsigned live_submissions;
};
struct nvmtl_backend_buffer { uint64_t size; };
struct nvmtl_backend_image { uint32_t width, height; };
struct nvmtl_backend_submission {
    nvmtl_backend_queue *queue;
    uint64_t sequence;
    fake_submission_state state;
};

static nvmtl_backend_status
f_device_create(const nvmtl_backend_device_desc *d, nvmtl_backend_device **out)
{
    if (!out) return NVMTL_BACKEND_INVALID_ARGUMENT;
    *out = NULL;
    if (!d || d->struct_size < sizeof(*d) ||
        d->abi_version != NVMTL_BACKEND_ABI_VERSION)
        return NVMTL_BACKEND_INVALID_ARGUMENT;
    *out = calloc(1, sizeof(**out));
    return *out ? NVMTL_BACKEND_OK : NVMTL_BACKEND_OUT_OF_MEMORY;
}

static void f_device_destroy(nvmtl_backend_device *d)
{
    assert(d);
    assert(d->live_buffers == 0);
    assert(d->live_images == 0);
    assert(d->live_queues == 0);
    assert(d->live_submissions == 0);
    free(d);
}

static nvmtl_backend_status
f_caps(nvmtl_backend_device *d, nvmtl_backend_caps *c)
{
    if (!d || !c || c->struct_size < sizeof(*c))
        return NVMTL_BACKEND_INVALID_ARGUMENT;
    c->abi_version = NVMTL_BACKEND_ABI_VERSION;
    c->pci_vendor_id = 0x10de;
    c->pci_device_id = 0x2584;
    c->dedicated_video_memory_bytes = 6ull * 1024 * 1024 * 1024;
    c->feature_flags = 0;
    return NVMTL_BACKEND_OK;
}

static nvmtl_backend_status
f_buffer_create(nvmtl_backend_device *d, const nvmtl_backend_buffer_desc *desc,
                nvmtl_backend_buffer **out)
{
    if (!out) return NVMTL_BACKEND_INVALID_ARGUMENT;
    *out = NULL;
    if (!d || !desc || desc->struct_size < sizeof(*desc) || !desc->size_bytes)
        return NVMTL_BACKEND_INVALID_ARGUMENT;
    nvmtl_backend_buffer *b = calloc(1, sizeof(*b));
    if (!b) return NVMTL_BACKEND_OUT_OF_MEMORY;
    b->size = desc->size_bytes;
    d->live_buffers++;
    *out = b;
    return NVMTL_BACKEND_OK;
}

static void
f_buffer_destroy(nvmtl_backend_device *d, nvmtl_backend_buffer *b)
{
    assert(d && b && d->live_buffers > 0);
    d->live_buffers--;
    free(b);
}

static nvmtl_backend_status
f_image_create(nvmtl_backend_device *d, const nvmtl_backend_image_desc *desc,
               nvmtl_backend_image **out)
{
    if (!out) return NVMTL_BACKEND_INVALID_ARGUMENT;
    *out = NULL;
    if (!d || !desc || desc->struct_size < sizeof(*desc) ||
        !desc->width || !desc->height || !desc->depth ||
        !desc->mip_levels || !desc->array_layers)
        return NVMTL_BACKEND_INVALID_ARGUMENT;
    nvmtl_backend_image *img = calloc(1, sizeof(*img));
    if (!img) return NVMTL_BACKEND_OUT_OF_MEMORY;
    img->width = desc->width;
    img->height = desc->height;
    d->live_images++;
    *out = img;
    return NVMTL_BACKEND_OK;
}

static void
f_image_destroy(nvmtl_backend_device *d, nvmtl_backend_image *img)
{
    assert(d && img && d->live_images > 0);
    d->live_images--;
    free(img);
}

static nvmtl_backend_status
f_queue_create(nvmtl_backend_device *d, nvmtl_backend_queue **out)
{
    if (!out) return NVMTL_BACKEND_INVALID_ARGUMENT;
    *out = NULL;
    if (!d) return NVMTL_BACKEND_INVALID_ARGUMENT;
    nvmtl_backend_queue *q = calloc(1, sizeof(*q));
    if (!q) return NVMTL_BACKEND_OUT_OF_MEMORY;
    q->device = d;
    d->live_queues++;
    *out = q;
    return NVMTL_BACKEND_OK;
}

static void f_queue_destroy(nvmtl_backend_queue *q)
{
    assert(q && q->live_submissions == 0);
    assert(q->device && q->device->live_queues > 0);
    q->device->live_queues--;
    free(q);
}

static nvmtl_backend_status
f_submit(nvmtl_backend_queue *q, const void *bytes, size_t n,
         nvmtl_backend_submission **out)
{
    if (!out) return NVMTL_BACKEND_INVALID_ARGUMENT;
    *out = NULL;
    if (!q || !bytes || n == 0) return NVMTL_BACKEND_INVALID_ARGUMENT;
    if (q->submitted == UINT64_MAX) return NVMTL_BACKEND_INTERNAL_ERROR;
    nvmtl_backend_submission *s = calloc(1, sizeof(*s));
    if (!s) return NVMTL_BACKEND_OUT_OF_MEMORY;
    s->queue = q;
    s->sequence = ++q->submitted;
    s->state = FAKE_PENDING;
    q->live_submissions++;
    q->device->live_submissions++;
    *out = s;
    return NVMTL_BACKEND_OK;
}

static nvmtl_backend_status
f_wait(nvmtl_backend_submission *s, uint64_t timeout_ns)
{
    (void)timeout_ns;
    if (!s) return NVMTL_BACKEND_INVALID_ARGUMENT;
    if (s->state == FAKE_DEVICE_LOST) return NVMTL_BACKEND_DEVICE_LOST;
    if (s->state != FAKE_COMPLETE) return NVMTL_BACKEND_TIMEOUT;
    /* A later submission cannot retire ahead of an earlier queue sequence. */
    if (s->sequence > s->queue->completed + 1)
        return NVMTL_BACKEND_TIMEOUT;
    if (s->sequence > s->queue->completed)
        s->queue->completed = s->sequence;
    return NVMTL_BACKEND_OK;
}

static void f_submission_destroy(nvmtl_backend_submission *s)
{
    assert(s && s->queue);
    assert(s->state != FAKE_PENDING);
    assert(s->queue->live_submissions > 0);
    assert(s->queue->device->live_submissions > 0);
    s->queue->live_submissions--;
    s->queue->device->live_submissions--;
    free(s);
}

static nvmtl_backend_status
f_error(nvmtl_backend_device *d, char *out, size_t n)
{
    if (!d || !out || n == 0) return NVMTL_BACKEND_INVALID_ARGUMENT;
    out[0] = '\0';
    return NVMTL_BACKEND_OK;
}


static void put16le(unsigned char *p, uint16_t v)
{
    p[0] = (unsigned char)v;
    p[1] = (unsigned char)(v >> 8);
}

static void put32le(unsigned char *p, uint32_t v)
{
    p[0] = (unsigned char)v;
    p[1] = (unsigned char)(v >> 8);
    p[2] = (unsigned char)(v >> 16);
    p[3] = (unsigned char)(v >> 24);
}

static void put64le(unsigned char *p, uint64_t v)
{
    put32le(p, (uint32_t)v);
    put32le(p + 4, (uint32_t)(v >> 32));
}

static void make_fill_stream(unsigned char bytes[64], uint64_t id)
{
    memset(bytes, 0, 64);
    put32le(bytes, NVMTL_CMD_STREAM_MAGIC);
    put16le(bytes + 4, NVMTL_CMD_STREAM_VERSION);
    put16le(bytes + 6, NVMTL_CMD_STREAM_HEADER_SIZE);
    put32le(bytes + 8, 64);
    put32le(bytes + 12, 1);
    put16le(bytes + 24, NVMTL_CMD_FILL_BUFFER);
    put32le(bytes + 28, NVMTL_CMD_FILL_BUFFER_SIZE);
    put64le(bytes + 32, id);
    put64le(bytes + 40, 8);
    put64le(bytes + 48, 16);
    put32le(bytes + 56, 0x5a);
}

int main(void)
{
    nvmtl_backend_ops ops = {
        sizeof(ops), NVMTL_BACKEND_ABI_VERSION,
        f_device_create, f_device_destroy, f_caps,
        f_buffer_create, f_buffer_destroy, f_image_create, f_image_destroy,
        f_queue_create, f_queue_destroy, f_submit, f_wait,
        f_submission_destroy, f_error
    };
    nvmtl_backend_device_desc dd = {
        sizeof(dd), NVMTL_BACKEND_ABI_VERSION, 0, 0
    };
    nvmtl_backend_caps caps = { sizeof(caps), 0, 0, 0, 0, 0 };
    nvmtl_backend_buffer_desc bd = { sizeof(bd), 0, 4096, 256 };
    nvmtl_backend_image_desc idesc = {
        sizeof(idesc), 64, 64, 1, 1, 1, 1, 0
    };
    nvmtl_backend_device *dev = NULL;
    nvmtl_backend_queue *queue = NULL;
    nvmtl_backend_buffer *buffer = NULL;
    nvmtl_backend_image *image = NULL;
    nvmtl_backend_submission *first = NULL;
    nvmtl_backend_submission *second = NULL;
    nvmtl_backend_submission *lost = NULL;
    const unsigned char command[] = { 0x4e, 0x56, 0x4b, 0x31 };
    char error[32];
    nvmtl_resource_entry resource_slots[2];
    nvmtl_resource_registry resource_registry;
    nvmtl_backend_submission_lifetime lifetime;
    unsigned char typed_stream[64];
    uint64_t retained_ids[2] = {0, 0};


    assert(nvmtl_backend_validate_ops(&ops) == NVMTL_BACKEND_OK);
    assert(nvmtl_backend_validate_ops(NULL) == NVMTL_BACKEND_INVALID_ARGUMENT);
    nvmtl_backend_ops bad = ops;
    bad.abi_version++;
    assert(nvmtl_backend_validate_ops(&bad) == NVMTL_BACKEND_UNSUPPORTED);
    bad = ops;
    bad.queue_submit = NULL;
    assert(nvmtl_backend_validate_ops(&bad) == NVMTL_BACKEND_UNSUPPORTED);
    bad = ops;
    bad.struct_size = (uint32_t)sizeof(ops) - 1;
    assert(nvmtl_backend_validate_ops(&bad) == NVMTL_BACKEND_UNSUPPORTED);

    assert(ops.device_create(&dd, &dev) == NVMTL_BACKEND_OK && dev);
    assert(ops.device_query_caps(dev, &caps) == NVMTL_BACKEND_OK);
    assert(caps.pci_vendor_id == 0x10de && caps.pci_device_id == 0x2584);
    assert(caps.dedicated_video_memory_bytes == 6ull * 1024 * 1024 * 1024);

    assert(ops.buffer_create(dev, &bd, &buffer) == NVMTL_BACKEND_OK && buffer);
    nvmtl_backend_buffer *invalid_buffer = buffer;
    nvmtl_backend_buffer_desc invalid_buffer_desc = bd;
    invalid_buffer_desc.size_bytes = 0;
    assert(ops.buffer_create(dev, &invalid_buffer_desc, &invalid_buffer) ==
           NVMTL_BACKEND_INVALID_ARGUMENT);
    assert(invalid_buffer == NULL);
    assert(ops.image_create(dev, &idesc, &image) == NVMTL_BACKEND_OK && image);
    nvmtl_backend_image *invalid_output = image;
    nvmtl_backend_image_desc invalid_image = idesc;
    invalid_image.width = 0;
    assert(ops.image_create(dev, &invalid_image, &invalid_output) ==
           NVMTL_BACKEND_INVALID_ARGUMENT);
    assert(invalid_output == NULL);

    assert(ops.queue_create(dev, &queue) == NVMTL_BACKEND_OK && queue);
    nvmtl_backend_submission *invalid_queue_submit = NULL;
    assert(ops.queue_submit(queue, command, 0, &invalid_queue_submit) ==
           NVMTL_BACKEND_INVALID_ARGUMENT);
    assert(invalid_queue_submit == NULL);
    queue->submitted = UINT64_MAX;
    assert(ops.queue_submit(queue, command, sizeof(command), &invalid_queue_submit) ==
           NVMTL_BACKEND_INTERNAL_ERROR);
    assert(invalid_queue_submit == NULL);
    queue->submitted = 0;
    assert(ops.queue_submit(queue, command, sizeof(command), &first) ==
           NVMTL_BACKEND_OK && first);
    assert(ops.queue_submit(queue, command, sizeof(command), &second) ==
           NVMTL_BACKEND_OK && second);
    assert(first->sequence == 1 && second->sequence == 2);
    assert(ops.submission_wait(first, 0) == NVMTL_BACKEND_TIMEOUT);
    assert(ops.submission_wait(second, 0) == NVMTL_BACKEND_TIMEOUT);

    /* Completion is controlled by the fake scheduler, not by queue_submit. */
    second->state = FAKE_COMPLETE;
    assert(ops.submission_wait(second, 1000000) == NVMTL_BACKEND_TIMEOUT);
    assert(queue->completed == 0);
    first->state = FAKE_COMPLETE;
    assert(ops.submission_wait(first, 1000000) == NVMTL_BACKEND_OK);
    assert(queue->completed == 1);
    assert(ops.submission_wait(second, 1000000) == NVMTL_BACKEND_OK);
    assert(queue->completed == 2);

    assert(ops.queue_submit(queue, command, sizeof(command), &lost) ==
           NVMTL_BACKEND_OK && lost);
    lost->state = FAKE_DEVICE_LOST;
    assert(ops.submission_wait(lost, 1000000) == NVMTL_BACKEND_DEVICE_LOST);

    nvmtl_backend_submission *invalid_submission = first;
    assert(ops.queue_submit(queue, NULL, sizeof(command), &invalid_submission) ==
           NVMTL_BACKEND_INVALID_ARGUMENT);
    assert(invalid_submission == NULL);
    assert(ops.device_last_error(dev, error, sizeof(error)) == NVMTL_BACKEND_OK);
    assert(error[0] == '\0');

    ops.submission_destroy(lost);
    ops.submission_destroy(second);
    ops.submission_destroy(first);

    /*
     * Start a fresh queue sequence for the isolated lifetime test. The earlier
     * DEVICE_LOST submission intentionally did not advance completed sequence.
     */
    queue->submitted = 0;
    queue->completed = 0;

    /*
     * The typed-stream lifetime bridge holds resources across TIMEOUT and
     * releases them only after backend completion.
     */
    nvmtl_resource_registry_init(&resource_registry, resource_slots, 2);
    assert(nvmtl_resource_register(&resource_registry, 303, 256) ==
           NVMTL_RESOURCE_OK);
    make_fill_stream(typed_stream, 303);
    nvmtl_backend_submission_lifetime_init(&lifetime);
    assert(nvmtl_backend_submit_command_stream(
        &ops, queue, &resource_registry, typed_stream, sizeof(typed_stream),
        retained_ids, 2, &lifetime) == NVMTL_BACKEND_OK);
    assert(lifetime.submission != NULL && lifetime.retained_count == 1);
    assert(nvmtl_resource_find(&resource_registry, 303, 0)->submission_refs == 1);
    assert(nvmtl_backend_submission_lifetime_wait(&ops, &lifetime, 0) ==
           NVMTL_BACKEND_TIMEOUT);
    assert(nvmtl_resource_find(&resource_registry, 303, 0)->submission_refs == 1);
    ((nvmtl_backend_submission *)lifetime.submission)->state = FAKE_COMPLETE;
    assert(nvmtl_backend_submission_lifetime_wait(
        &ops, &lifetime, 1000000) == NVMTL_BACKEND_OK);
    assert(nvmtl_resource_find(&resource_registry, 303, 0)->submission_refs == 0);
    assert(nvmtl_backend_submission_lifetime_destroy(&ops, &lifetime) ==
           NVMTL_BACKEND_OK);
    assert(nvmtl_resource_destroy(&resource_registry, 303) == NVMTL_RESOURCE_OK);

    /* A backend submit failure rolls back retained resource references. */
    assert(nvmtl_resource_register(&resource_registry, 404, 256) ==
           NVMTL_RESOURCE_OK);
    make_fill_stream(typed_stream, 404);
    queue->submitted = UINT64_MAX;
    nvmtl_backend_submission_lifetime_init(&lifetime);
    assert(nvmtl_backend_submit_command_stream(
        &ops, queue, &resource_registry, typed_stream, sizeof(typed_stream),
        retained_ids, 2, &lifetime) == NVMTL_BACKEND_INTERNAL_ERROR);
    assert(lifetime.submission == NULL && lifetime.resources_released);
    assert(nvmtl_resource_find(&resource_registry, 404, 0)->submission_refs == 0);
    queue->submitted = 1;
    assert(nvmtl_resource_destroy(&resource_registry, 404) == NVMTL_RESOURCE_OK);

    /* Invalid typed streams are rejected before backend submission. */
    typed_stream[0] ^= 0xff;
    nvmtl_backend_submission_lifetime_init(&lifetime);
    assert(nvmtl_backend_submit_command_stream(
        &ops, queue, &resource_registry, typed_stream, sizeof(typed_stream),
        retained_ids, 2, &lifetime) == NVMTL_BACKEND_INVALID_ARGUMENT);
    typed_stream[0] ^= 0xff;

    ops.queue_destroy(queue);
    ops.image_destroy(dev, image);
    ops.buffer_destroy(dev, buffer);
    ops.device_destroy(dev);
    puts("backend contract: PASS (async, ordering, timeout, device-loss, typed-stream resource lifetime, overflow)");
    return 0;
}
