#define _GNU_SOURCE
#include "wl.h"
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include <foundation/library.h>

extern void sinty_cast_registry_event(void *, void *, uint32_t, const fdn_string *, uint32_t);
extern void sinty_cast_name_event(void *, void *, uint32_t, const uint8_t *, size_t);
extern void sinty_cast_frame_event(void *, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);

struct registry_wire;

struct output_notice {
    struct registry_wire *wire;
    struct wl_output *output;
    uint32_t rank;
};

struct registry_wire {
    struct wl_registry *proxy;
    void *state;
    struct output_notice outputs[16];
};

static void global(void *data, struct wl_registry *registry, uint32_t id,
                   const char *name, uint32_t version)
{
    struct registry_wire *wire = data;
    fdn_string type = fdn_string_static(name, strlen(name));
    (void)registry;
    if (wire->state)
        sinty_cast_registry_event(wire->state, wire, id, &type, version);
}

static void global_remove(void *data, struct wl_registry *registry, uint32_t id)
{
    (void)data;
    (void)registry;
    (void)id;
}

static const struct wl_registry_listener registry_listener = { global, global_remove };

void *sinty_cast_registry_begin(struct wl_display *display, void *state)
{
    struct registry_wire *wire = calloc(1, sizeof *wire);
    if (!wire)
        return NULL;
    wire->state = state;
    wire->proxy = wl_display_get_registry(display);
    if (!wire->proxy || wl_registry_add_listener(wire->proxy, &registry_listener, wire) < 0) {
        if (wire->proxy)
            wl_registry_destroy(wire->proxy);
        free(wire);
        return NULL;
    }
    return wire;
}

void sinty_cast_registry_stop(struct registry_wire *wire)
{
    wire->state = NULL;
}

void sinty_cast_registry_end(struct registry_wire *wire)
{
    for (size_t i = 0; i < sizeof wire->outputs / sizeof wire->outputs[0]; i++)
        if (wire->outputs[i].output)
            wl_output_destroy(wire->outputs[i].output);
    wl_registry_destroy(wire->proxy);
    free(wire);
}

static int output_event(const void *data, void *target, uint32_t opcode,
                        const struct wl_message *message, union wl_argument *args)
{
    const struct output_notice *notice = data;
    (void)message;
    if (notice->wire->state && opcode == 4 && args[0].s)
        sinty_cast_name_event(notice->wire->state, target, notice->rank,
                              (const uint8_t *)args[0].s, strlen(args[0].s));
    return 0;
}

void *sinty_cast_bind_output(struct registry_wire *wire, uint32_t id, uint32_t version,
                             uint32_t rank)
{
    if (rank >= sizeof wire->outputs / sizeof wire->outputs[0])
        return NULL;
    struct wl_output *output = wl_registry_bind(wire->proxy, id, &wl_output_interface, version);
    if (!output)
        return NULL;
    struct output_notice *notice = &wire->outputs[rank];
    *notice = (struct output_notice){ wire, output, rank };
    if (wl_proxy_add_dispatcher((struct wl_proxy *)output, output_event, notice, NULL) < 0) {
        wl_output_destroy(output);
        notice->output = NULL;
        return NULL;
    }
    return output;
}

void *sinty_cast_bind_shm(struct registry_wire *wire, uint32_t id, uint32_t version)
{
    return wl_registry_bind(wire->proxy, id, &wl_shm_interface, version);
}

void *sinty_cast_bind_capture(struct registry_wire *wire, uint32_t id, uint32_t version)
{
    return wl_registry_bind(wire->proxy, id, &zwlr_screencopy_manager_v1_interface, version);
}

void sinty_cast_shm_end(struct wl_shm *shm)
{
    wl_shm_destroy(shm);
}

void sinty_cast_capture_end(struct zwlr_screencopy_manager_v1 *manager)
{
    zwlr_screencopy_manager_v1_destroy(manager);
}

static int frame_event(const void *data, void *target, uint32_t opcode,
                       const struct wl_message *message, union wl_argument *args)
{
    uint32_t version = wl_proxy_get_version(target);
    void *state = (void *)data;
    (void)message;
    switch (opcode) {
    case 0:
        sinty_cast_frame_event(state, version, opcode, args[0].u, args[1].u, args[2].u, args[3].u);
        break;
    case 1:
        sinty_cast_frame_event(state, version, opcode, args[0].u, 0, 0, 0);
        break;
    case 2:
        sinty_cast_frame_event(state, version, opcode, args[0].u, args[1].u, args[2].u, 0);
        break;
    case 3:
    case 6:
        sinty_cast_frame_event(state, version, opcode, 0, 0, 0, 0);
        break;
    }
    return 0;
}

void *sinty_cast_frame_begin(struct zwlr_screencopy_manager_v1 *manager,
                             struct wl_output *output, void *state)
{
    struct zwlr_screencopy_frame_v1 *frame =
        zwlr_screencopy_manager_v1_capture_output(manager, 1, output);
    if (frame && wl_proxy_add_dispatcher((struct wl_proxy *)frame, frame_event, state, NULL) < 0) {
        zwlr_screencopy_frame_v1_destroy(frame);
        return NULL;
    }
    return frame;
}

void sinty_cast_frame_copy(struct zwlr_screencopy_frame_v1 *frame, struct wl_buffer *buffer,
                           bool damage)
{
    if (damage)
        zwlr_screencopy_frame_v1_copy_with_damage(frame, buffer);
    else
        zwlr_screencopy_frame_v1_copy(frame, buffer);
}

void sinty_cast_frame_end(struct zwlr_screencopy_frame_v1 *frame)
{
    zwlr_screencopy_frame_v1_destroy(frame);
}

void *sinty_cast_pool_buffer(struct wl_shm *shm, int fd, int size, int width, int height,
                             int stride, uint32_t format)
{
    struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, size);
    if (!pool)
        return NULL;
    struct wl_buffer *buffer = wl_shm_pool_create_buffer(pool, 0, width, height, stride, format);
    wl_shm_pool_destroy(pool);
    return buffer;
}

void sinty_cast_buffer_end(struct wl_buffer *buffer)
{
    wl_buffer_destroy(buffer);
}

void *sinty_cast_map_buffer(int fd, size_t size)
{
    void *map = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    return map == MAP_FAILED ? NULL : map;
}

uint8_t *sinty_cast_alloc(size_t size)
{
    return malloc(size);
}
