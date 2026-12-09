#include "nvmtl_backend.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

struct nvmtl_backend_device { unsigned live_buffers; };
struct nvmtl_backend_queue { unsigned submitted; };
struct nvmtl_backend_buffer { uint64_t size; };
struct nvmtl_backend_image { uint32_t width, height; };
struct nvmtl_backend_submission { int complete; };

static nvmtl_backend_status f_device_create(const nvmtl_backend_device_desc *d, nvmtl_backend_device **out) {
    if (!d || !out || d->struct_size < sizeof(*d) || d->abi_version != NVMTL_BACKEND_ABI_VERSION) return NVMTL_BACKEND_INVALID_ARGUMENT;
    *out = calloc(1, sizeof(**out));
    return *out ? NVMTL_BACKEND_OK : NVMTL_BACKEND_OUT_OF_MEMORY;
}
static void f_device_destroy(nvmtl_backend_device *d) { assert(d && d->live_buffers == 0); free(d); }
static nvmtl_backend_status f_caps(nvmtl_backend_device *d, nvmtl_backend_caps *c) {
    if (!d || !c || c->struct_size < sizeof(*c)) return NVMTL_BACKEND_INVALID_ARGUMENT;
    c->abi_version = NVMTL_BACKEND_ABI_VERSION; c->pci_vendor_id = 0x10de; c->pci_device_id = 0x2584;
    c->dedicated_video_memory_bytes = 6ull * 1024 * 1024 * 1024; c->feature_flags = 0;
    return NVMTL_BACKEND_OK;
}
static nvmtl_backend_status f_buffer_create(nvmtl_backend_device *d, const nvmtl_backend_buffer_desc *desc, nvmtl_backend_buffer **out) {
    if (!d || !desc || !out || desc->struct_size < sizeof(*desc) || !desc->size_bytes) return NVMTL_BACKEND_INVALID_ARGUMENT;
    nvmtl_backend_buffer *b = calloc(1, sizeof(*b));
    if (!b) return NVMTL_BACKEND_OUT_OF_MEMORY;
    b->size = desc->size_bytes; d->live_buffers++; *out = b;
    return NVMTL_BACKEND_OK;
}
static void f_buffer_destroy(nvmtl_backend_device *d, nvmtl_backend_buffer *b) { assert(d && b && d->live_buffers); d->live_buffers--; free(b); }
static nvmtl_backend_status f_image_create(nvmtl_backend_device *d, const nvmtl_backend_image_desc *desc, nvmtl_backend_image **out) {
    if (!d || !desc || !out || desc->struct_size < sizeof(*desc) || !desc->width || !desc->height || !desc->depth || !desc->mip_levels || !desc->array_layers)
        return NVMTL_BACKEND_INVALID_ARGUMENT;
    nvmtl_backend_image *img = calloc(1, sizeof(*img));
    if (!img) return NVMTL_BACKEND_OUT_OF_MEMORY;
    img->width = desc->width; img->height = desc->height; *out = img;
    return NVMTL_BACKEND_OK;
}
static void f_image_destroy(nvmtl_backend_device *d, nvmtl_backend_image *img) { assert(d && img); free(img); }
static nvmtl_backend_status f_queue_create(nvmtl_backend_device *d, nvmtl_backend_queue **out) {
    if (!d || !out) return NVMTL_BACKEND_INVALID_ARGUMENT;
    *out = calloc(1, sizeof(**out));
    return *out ? NVMTL_BACKEND_OK : NVMTL_BACKEND_OUT_OF_MEMORY;
}
static void f_queue_destroy(nvmtl_backend_queue *q) { free(q); }
static nvmtl_backend_status f_submit(nvmtl_backend_queue *q, const void *bytes, size_t n, nvmtl_backend_submission **out) {
    if (!q || !bytes || !n || !out) return NVMTL_BACKEND_INVALID_ARGUMENT;
    nvmtl_backend_submission *s = calloc(1, sizeof(*s));
    if (!s) return NVMTL_BACKEND_OUT_OF_MEMORY;
    q->submitted++; s->complete = 1; *out = s;
    return NVMTL_BACKEND_OK;
}
static nvmtl_backend_status f_wait(nvmtl_backend_submission *s, uint64_t timeout) { (void)timeout; return s && s->complete ? NVMTL_BACKEND_OK : NVMTL_BACKEND_TIMEOUT; }
static void f_submission_destroy(nvmtl_backend_submission *s) { free(s); }
static nvmtl_backend_status f_error(nvmtl_backend_device *d, char *out, size_t n) {
    if (!d || !out || !n) return NVMTL_BACKEND_INVALID_ARGUMENT;
    out[0] = '\0';
    return NVMTL_BACKEND_OK;
}

int main(void) {
    nvmtl_backend_ops ops = { sizeof(ops), NVMTL_BACKEND_ABI_VERSION, f_device_create, f_device_destroy,
        f_caps, f_buffer_create, f_buffer_destroy, f_image_create, f_image_destroy, f_queue_create, f_queue_destroy, f_submit,
        f_wait, f_submission_destroy, f_error };
    nvmtl_backend_device_desc dd = { sizeof(dd), NVMTL_BACKEND_ABI_VERSION, 0, 0 };
    nvmtl_backend_caps caps = { sizeof(caps), 0, 0, 0, 0, 0 };
    nvmtl_backend_buffer_desc bd = { sizeof(bd), 0, 4096, 256 };
    nvmtl_backend_image_desc idesc = { sizeof(idesc), 64, 64, 1, 1, 1, 1, 0 };
    nvmtl_backend_device *dev = NULL; nvmtl_backend_queue *queue = NULL;
    nvmtl_backend_buffer *buffer = NULL; nvmtl_backend_image *image = NULL; nvmtl_backend_submission *submission = NULL;
    const unsigned char command[] = { 0x4e, 0x56, 0x4b, 0x31 };
    char error[32];

    assert(nvmtl_backend_validate_ops(&ops) == NVMTL_BACKEND_OK);
    assert(nvmtl_backend_validate_ops(NULL) == NVMTL_BACKEND_INVALID_ARGUMENT);
    nvmtl_backend_ops bad = ops; bad.abi_version++;
    assert(nvmtl_backend_validate_ops(&bad) == NVMTL_BACKEND_UNSUPPORTED);
    bad = ops; bad.queue_submit = NULL;
    assert(nvmtl_backend_validate_ops(&bad) == NVMTL_BACKEND_UNSUPPORTED);
    bad = ops; bad.struct_size = (uint32_t)sizeof(ops) - 1;
    assert(nvmtl_backend_validate_ops(&bad) == NVMTL_BACKEND_UNSUPPORTED);

    assert(ops.device_create(&dd, &dev) == NVMTL_BACKEND_OK && dev);
    assert(ops.device_query_caps(dev, &caps) == NVMTL_BACKEND_OK);
    assert(caps.pci_vendor_id == 0x10de && caps.pci_device_id == 0x2584);
    assert(caps.dedicated_video_memory_bytes == 6ull * 1024 * 1024 * 1024);
    assert(ops.buffer_create(dev, &bd, &buffer) == NVMTL_BACKEND_OK && buffer);
    assert(ops.image_create(dev, &idesc, &image) == NVMTL_BACKEND_OK && image);
    nvmtl_backend_image_desc invalid_image = idesc; invalid_image.width = 0;
    assert(ops.image_create(dev, &invalid_image, &image) == NVMTL_BACKEND_INVALID_ARGUMENT);
    assert(ops.queue_create(dev, &queue) == NVMTL_BACKEND_OK && queue);
    assert(ops.queue_submit(queue, command, sizeof(command), &submission) == NVMTL_BACKEND_OK && submission);
    assert(ops.queue_submit(queue, NULL, sizeof(command), &submission) == NVMTL_BACKEND_INVALID_ARGUMENT);
    assert(ops.submission_wait(submission, 1000000) == NVMTL_BACKEND_OK);
    assert(ops.device_last_error(dev, error, sizeof(error)) == NVMTL_BACKEND_OK && error[0] == '\0');
    ops.submission_destroy(submission); ops.queue_destroy(queue); ops.image_destroy(dev, image); ops.buffer_destroy(dev, buffer); ops.device_destroy(dev);
    puts("backend contract: PASS");
    return 0;
}
