#include <gst/allocators/gstdrmdumb.h>
#include <gst/allocators/gstdmabuf.h>
#include <sys/mman.h>
#include <xf86drm.h>

struct drm_state {
	gint fd;
	gchar *path;
	GstAllocator *dma;
};

struct dumb_state {
	gpointer address;
	gsize size;
	guint32 handle;
	guint32 maps;
};

struct dumb_memory {
	GstMemory memory;
	struct dumb_state state;
	GMutex lock;
};

struct _GstDRMDumbAllocator {
	GstAllocator parent;
	struct drm_state state;
};

extern void sinty_drm_open_fd(GstAllocator *allocator, gint fd);
extern void sinty_drm_open_path(GstAllocator *allocator, const gchar *path);
extern void sinty_drm_close(GstAllocator *allocator);
extern gpointer sinty_drm_map(GstMemory *memory);
extern void sinty_drm_unmap(GstMemory *memory);
extern void sinty_drm_free(GstAllocator *allocator, GstMemory *memory);

G_DEFINE_TYPE(GstDRMDumbAllocator, gst_drm_dumb_allocator, GST_TYPE_ALLOCATOR)

static void bad_property(GObject *object, guint id, GParamSpec *spec, int line)
{
	g_log("GStreamer-Allocators", G_LOG_LEVEL_WARNING,
		"../gst-libs/gst/allocators/gstdrmdumb.c:%d: invalid property id %u for \"%s\" of type '%s' in '%s'",
		line, id, spec->name, G_PARAM_SPEC_TYPE_NAME(spec), G_OBJECT_TYPE_NAME(object));
}

static void set_property(GObject *object, guint id, const GValue *value, GParamSpec *spec)
{
	switch (id) {
	case 1:
		sinty_drm_open_fd(GST_ALLOCATOR(object), g_value_get_int(value));
		break;
	case 2:
		sinty_drm_open_path(GST_ALLOCATOR(object), g_value_get_string(value));
		break;
	default:
		bad_property(object, id, spec, 427);
	}
}

static void get_property(GObject *object, guint id, GValue *value, GParamSpec *spec)
{
	GstDRMDumbAllocator *self = (GstDRMDumbAllocator *)object;
	switch (id) {
	case 1:
		g_value_set_int(value, self->state.fd);
		break;
	case 2:
		g_value_set_string(value, self->state.path);
		break;
	default:
		bad_property(object, id, spec, 446);
	}
}

static void finalize(GObject *object)
{
	sinty_drm_close(GST_ALLOCATOR(object));
	G_OBJECT_CLASS(gst_drm_dumb_allocator_parent_class)->finalize(object);
}

static gpointer map_memory(GstMemory *memory, gsize size, GstMapFlags flags)
{
	(void)size;
	(void)flags;
	return sinty_drm_map(memory);
}

static void gst_drm_dumb_allocator_class_init(GstDRMDumbAllocatorClass *klass)
{
	GObjectClass *object = G_OBJECT_CLASS(klass);
	object->get_property = get_property;
	object->set_property = set_property;
	object->finalize = finalize;
	GST_ALLOCATOR_CLASS(klass)->free = sinty_drm_free;
	GParamFlags flags = G_PARAM_READWRITE | G_PARAM_STATIC_STRINGS | G_PARAM_CONSTRUCT_ONLY;
	GParamSpec *properties[] = { NULL,
		g_param_spec_int("drm-fd", "DRM fd", "DRM file descriptor", -1, G_MAXINT, -1, flags),
		g_param_spec_string("drm-device-path", "DRM device path", "DRM device path", NULL, flags)
	};
	g_object_class_install_properties(object, G_N_ELEMENTS(properties), properties);
	(void)_gst_debug_category_new("drmdumballocator", 0, "DRM dumb buffer allocator");
}

static void gst_drm_dumb_allocator_init(GstDRMDumbAllocator *self)
{
	GstAllocator *allocator = GST_ALLOCATOR(self);
	self->state.fd = -1;
	self->state.dma = gst_dmabuf_allocator_new();
	allocator->mem_type = "DRMDumbMemory";
	allocator->mem_map = map_memory;
	allocator->mem_unmap = sinty_drm_unmap;
	GST_OBJECT_FLAG_SET(allocator, GST_ALLOCATOR_FLAG_CUSTOM_ALLOC);
}

struct drm_state *sinty_drm_state(GstDRMDumbAllocator *allocator)
{
	return &allocator->state;
}

struct dumb_state *sinty_dumb_state(struct dumb_memory *memory)
{
	return &memory->state;
}

void sinty_dumb_lock(struct dumb_memory *memory)
{
	g_mutex_lock(&memory->lock);
}

void sinty_dumb_unlock(struct dumb_memory *memory)
{
	g_mutex_unlock(&memory->lock);
}

GstMemory *sinty_dumb_new(void)
{
	struct dumb_memory *memory = g_malloc0(sizeof *memory);
	g_mutex_init(&memory->lock);
	return &memory->memory;
}

void sinty_dumb_release(struct dumb_memory *memory)
{
	g_mutex_clear(&memory->lock);
	g_free(memory);
}

void sinty_dumb_init(GstAllocator *allocator, GstMemory *memory, gsize size)
{
	gst_memory_init(memory, 0, allocator, NULL, size, 0, 0, size);
}

GstAllocator *sinty_drm_new_fd(gint fd)
{
	return gst_object_ref_sink(g_object_new(GST_TYPE_DRM_DUMB_ALLOCATOR, "drm-fd", fd, NULL));
}

GstAllocator *sinty_drm_new_path(const gchar *path)
{
	return gst_object_ref_sink(g_object_new(GST_TYPE_DRM_DUMB_ALLOCATOR, "drm-device-path",
		path, NULL));
}

void sinty_drm_assertion(const gchar *function, gint line, const gchar *condition)
{
	g_assertion_message_expr("GStreamer-Allocators", "../gst-libs/gst/allocators/gstdrmdumb.c",
		line, function, condition);
}

int sinty_dumb_create(int fd, struct drm_mode_create_dumb *buffer)
{
	return drmIoctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, buffer);
}

int sinty_dumb_map_ioctl(int fd, struct drm_mode_map_dumb *mapping)
{
	return drmIoctl(fd, DRM_IOCTL_MODE_MAP_DUMB, mapping);
}

void sinty_dumb_destroy(int fd, guint32 handle)
{
	struct drm_mode_destroy_dumb args = { .handle = handle };
	(void)drmIoctl(fd, DRM_IOCTL_MODE_DESTROY_DUMB, &args);
}

gpointer sinty_dumb_mmap(int fd, gint64 offset, gsize size)
{
	void *address = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, offset);
	return address == MAP_FAILED ? NULL : address;
}
