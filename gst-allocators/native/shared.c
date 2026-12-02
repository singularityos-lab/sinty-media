#define _GNU_SOURCE
#include <fcntl.h>
#include <stdint.h>
#include <gst/allocators/gstphysmemory.h>
#include <gst/allocators/gstshmallocator.h>

struct allocation_params {
	gsize align, prefix, padding;
	GstMemoryFlags flags;
};

extern GstMemory *sinty_shm_alloc(GstAllocator *allocator, gsize size,
	GstAllocationParams *params);
extern void sinty_shm_initialize(GstMemory *memory, guint8 *data,
	const struct allocation_params *params, gsize size, gsize capacity);

G_DEFINE_INTERFACE(GstPhysMemoryAllocator, gst_phys_memory_allocator, GST_TYPE_ALLOCATOR)
G_DEFINE_TYPE(GstShmAllocator, gst_shm_allocator, GST_TYPE_FD_ALLOCATOR)

static void gst_phys_memory_allocator_default_init(GstPhysMemoryAllocatorInterface *iface)
{
	(void)iface;
}

GstPhysMemoryAllocatorInterface *sinty_phys_interface(GstAllocator *allocator)
{
	return g_type_interface_peek(G_OBJECT_GET_CLASS(allocator), GST_TYPE_PHYS_MEMORY_ALLOCATOR);
}

gboolean sinty_phys_has_address(GstPhysMemoryAllocatorInterface *iface)
{
	return iface->get_phys_addr != NULL;
}

guintptr sinty_phys_address(GstPhysMemoryAllocatorInterface *iface,
	GstAllocator *allocator, GstMemory *memory)
{
	return iface->get_phys_addr((GstPhysMemoryAllocator *)allocator, memory);
}

static void gst_shm_allocator_class_init(GstShmAllocatorClass *klass)
{
	GST_ALLOCATOR_CLASS(klass)->alloc = sinty_shm_alloc;
	(void)_gst_debug_category_new("shmallocator", 0, "Shared memory allocator");
}

static void gst_shm_allocator_init(GstShmAllocator *self)
{
	GstAllocator *allocator = GST_ALLOCATOR(self);
	allocator->mem_type = GST_ALLOCATOR_SHM;
	GST_OBJECT_FLAG_SET(allocator, GST_ALLOCATOR_FLAG_NO_COPY);
}

void gst_shm_allocator_init_once(void)
{
	static gsize initialized;
	if (g_once_init_enter(&initialized)) {
		GstAllocator *allocator = gst_object_ref_sink(g_object_new(GST_TYPE_SHM_ALLOCATOR, NULL));
		gst_allocator_register(GST_ALLOCATOR_SHM, allocator);
		g_once_init_leave(&initialized, 1);
	}
}

GstAllocator *gst_shm_allocator_get(void)
{
	return gst_allocator_find(GST_ALLOCATOR_SHM);
}

void sinty_allocation_params(const GstAllocationParams *in, struct allocation_params *out)
{
	*out = (struct allocation_params){ in->align, in->prefix, in->padding, in->flags };
}

void sinty_memory_sizes(GstMemory *memory, gsize max, gsize alignment, gsize offset, gsize size)
{
	memory->maxsize = max;
	memory->align = alignment;
	memory->offset = offset;
	memory->size = size;
}

gsize sinty_memory_alignment(void)
{
	return gst_memory_alignment;
}

gsize sinty_allocator_pointer(const void *data)
{
	return (uintptr_t)data;
}

gboolean sinty_shm_map_initialize(GstMemory *memory, const struct allocation_params *params,
	gsize size, gsize capacity)
{
	GstMapInfo info;
	if (!gst_memory_map(memory, &info, GST_MAP_READWRITE))
		return FALSE;
	sinty_shm_initialize(memory, info.data, params, size, capacity);
	gst_memory_unmap(memory, &info);
	return TRUE;
}

int sinty_shrink_seal(int fd)
{
	return fcntl(fd, F_ADD_SEALS, F_SEAL_SHRINK);
}
