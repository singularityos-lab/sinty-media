#include <gst/allocators/gstdmabuf.h>
#include <linux/dma-buf.h>
#include <sys/ioctl.h>
#include <sys/mman.h>

struct memory_info {
	GstMemory *parent;
	GstAllocator *allocator;
	gsize max;
	gsize alignment;
	gsize offset;
	gsize size;
	guint flags;
};

struct fd_state {
	gint fd;
	GstFdMemoryFlags flags;
	gpointer address;
	gint protection;
	gint count;
};

struct fd_memory {
	GstMemory memory;
	struct fd_state state;
	GMutex lock;
};

extern gpointer sinty_fd_map(GstMemory *memory, gsize size, GstMapFlags flags);
extern void sinty_fd_unmap(GstMemory *memory);
extern void sinty_fd_free(GstMemory *memory);
extern GstMemory *sinty_fd_share(GstMemory *memory, gssize offset, gssize length);
extern gboolean sinty_fd_span(GstMemory *first, GstMemory *second, gsize *offset);
extern gpointer sinty_dma_map(GstMemory *memory, GstMapInfo *mapping, gsize size);
extern void sinty_dma_unmap(GstMemory *memory, GstMapInfo *mapping);

G_DEFINE_TYPE(GstFdAllocator, gst_fd_allocator, GST_TYPE_ALLOCATOR)
G_DEFINE_TYPE(GstDmaBufAllocator, gst_dmabuf_allocator, GST_TYPE_FD_ALLOCATOR)

static void free_memory(GstAllocator *allocator, GstMemory *memory)
{
	(void)allocator;
	sinty_fd_free(memory);
}

static void gst_fd_allocator_class_init(GstFdAllocatorClass *klass)
{
	GstAllocatorClass *allocator = GST_ALLOCATOR_CLASS(klass);
	allocator->alloc = NULL;
	allocator->free = free_memory;
	(void)_gst_debug_category_new("fdmemory", 0, "GstFdMemory and GstFdAllocator");
}

static void gst_fd_allocator_init(GstFdAllocator *self)
{
	GstAllocator *allocator = GST_ALLOCATOR(self);
	allocator->mem_type = GST_ALLOCATOR_FD;
	allocator->mem_map = sinty_fd_map;
	allocator->mem_unmap = sinty_fd_unmap;
	allocator->mem_share = sinty_fd_share;
	allocator->mem_is_span = sinty_fd_span;
	GST_OBJECT_FLAG_SET(allocator, GST_ALLOCATOR_FLAG_CUSTOM_ALLOC);
}

static void gst_dmabuf_allocator_class_init(GstDmaBufAllocatorClass *klass)
{
	(void)klass;
	(void)_gst_debug_category_new("dmabuf", 0, "dmabuf memory");
}

static void gst_dmabuf_allocator_init(GstDmaBufAllocator *self)
{
	GstAllocator *allocator = GST_ALLOCATOR(self);
	allocator->mem_type = GST_ALLOCATOR_DMABUF;
	allocator->mem_map_full = sinty_dma_map;
	allocator->mem_unmap_full = sinty_dma_unmap;
}

GstAllocator *gst_fd_allocator_new(void)
{
	return gst_object_ref_sink(g_object_new(GST_TYPE_FD_ALLOCATOR, NULL));
}

GstAllocator *gst_dmabuf_allocator_new(void)
{
	return gst_object_ref_sink(g_object_new(GST_TYPE_DMABUF_ALLOCATOR, NULL));
}

gint sinty_fd_instance(GstAllocator *allocator)
{
	return GST_IS_FD_ALLOCATOR(allocator);
}

gint sinty_dma_instance(GstAllocator *allocator)
{
	return GST_IS_DMABUF_ALLOCATOR(allocator);
}

void sinty_memory_info(GstMemory *memory, struct memory_info *out)
{
	*out = (struct memory_info){ memory->parent, memory->allocator, memory->maxsize,
		memory->align, memory->offset, memory->size, GST_MINI_OBJECT_FLAGS(memory) };
}

GstMemory *sinty_fd_memory_new(const struct memory_info *info, gint fd, GstFdMemoryFlags flags)
{
	struct fd_memory *memory = g_malloc0(sizeof *memory);
	gst_memory_init(&memory->memory, info->flags, info->allocator, info->parent,
		info->max, info->alignment, info->offset, info->size);
	memory->state.fd = fd;
	memory->state.flags = flags;
	g_mutex_init(&memory->lock);
	return &memory->memory;
}

struct fd_state *sinty_fd_state(GstMemory *memory)
{
	return &((struct fd_memory *)memory)->state;
}

void sinty_fd_lock(GstMemory *memory)
{
	g_mutex_lock(&((struct fd_memory *)memory)->lock);
}

void sinty_fd_unlock(GstMemory *memory)
{
	g_mutex_unlock(&((struct fd_memory *)memory)->lock);
}

void sinty_fd_release(GstMemory *memory)
{
	g_mutex_clear(&((struct fd_memory *)memory)->lock);
	g_free(memory);
}

void sinty_fd_warn_mapped(GstMemory *memory)
{
	g_log("GStreamer-Allocators", G_LOG_LEVEL_WARNING,
		"../gst-libs/gst/allocators/gstfdmemory.c:64:%s: Freeing memory %p still mapped",
		"gst_fd_mem_free", (void *)memory);
}

void sinty_allocator_critical(const gchar *name, const gchar *test)
{
	g_log("GStreamer-Allocators", G_LOG_LEVEL_CRITICAL, "%s: assertion '%s' failed", name, test);
}

gpointer sinty_fd_mmap(gint fd, gsize size, gint protection, gint flags)
{
	void *address = mmap(NULL, size, protection, flags, fd, 0);
	return address == MAP_FAILED ? NULL : address;
}

GstMapFlags sinty_dma_map_flags(GstMapInfo *mapping)
{
	return mapping->flags;
}

gpointer sinty_dma_call_map(GstMemory *memory, gsize size, GstMapFlags flags)
{
	return memory->allocator->mem_map(memory, size, flags);
}

void sinty_dma_call_unmap(GstMemory *memory)
{
	memory->allocator->mem_unmap(memory);
}

void sinty_dma_sync(gint fd, guint64 flags)
{
	struct dma_buf_sync sync = { .flags = flags };
	(void)ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync);
}
