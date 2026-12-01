#define _GNU_SOURCE
#include <fcntl.h>
#include <linux/udmabuf.h>
#include <sys/ioctl.h>
#include <gst/allocators/gstudmabufallocator.h>
#include <gst/allocators/gstdmabuf.h>

struct _GstUdmabufAllocator {
	GstDmaBufAllocator parent;
	int device;
};

extern GstMemory *sinty_udma_alloc(GstAllocator *allocator, gsize size,
	GstAllocationParams *params);
extern int sinty_udma_open(void);
extern void sinty_udma_close(int fd);
extern void sinty_udma_register(void);

G_DEFINE_TYPE(GstUdmabufAllocator, gst_udmabuf_allocator, GST_TYPE_DMABUF_ALLOCATOR)

static void finalize(GObject *object)
{
	GstUdmabufAllocator *self = (GstUdmabufAllocator *)object;
	sinty_udma_close(self->device);
	G_OBJECT_CLASS(gst_udmabuf_allocator_parent_class)->finalize(object);
}

static void gst_udmabuf_allocator_class_init(GstUdmabufAllocatorClass *klass)
{
	GST_ALLOCATOR_CLASS(klass)->alloc = sinty_udma_alloc;
	G_OBJECT_CLASS(klass)->finalize = finalize;
	(void)_gst_debug_category_new("udmabuf-allocator", 0, "udmabuf allocator");
	(void)_gst_debug_get_category("GST_PERFORMANCE");
}

static void gst_udmabuf_allocator_init(GstUdmabufAllocator *self)
{
	GstAllocator *allocator = GST_ALLOCATOR(self);
	allocator->mem_type = GST_ALLOCATOR_UDMABUF;
	self->device = sinty_udma_open();
	GST_OBJECT_FLAG_UNSET(allocator, GST_ALLOCATOR_FLAG_CUSTOM_ALLOC);
}

void gst_udmabuf_allocator_init_once(void)
{
	static gsize initialized;
	if (g_once_init_enter(&initialized)) {
		sinty_udma_register();
		g_once_init_leave(&initialized, 1);
	}
}

GstAllocator *gst_udmabuf_allocator_get(void)
{
	gst_udmabuf_allocator_init_once();
	return gst_allocator_find(GST_ALLOCATOR_UDMABUF);
}

GstAllocator *sinty_udma_new(void)
{
	return gst_object_ref_sink(g_object_new(GST_TYPE_UDMABUF_ALLOCATOR, NULL));
}

int sinty_udma_device_fd(GstUdmabufAllocator *self)
{
	return self->device;
}

int sinty_allocator_open_rw(const char *path)
{
	return open(path, O_RDWR | O_CLOEXEC);
}

int sinty_udma_create(int device, int fd, guint64 size)
{
	struct udmabuf_create args = { .memfd = fd, .flags = UDMABUF_FLAGS_CLOEXEC, .size = size };
	return ioctl(device, UDMABUF_CREATE, &args);
}
