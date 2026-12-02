#include <stddef.h>
#include <stdlib.h>
#include <stdint.h>
#include <sys/mman.h>

uint8_t *sinty_media_map(int fd, size_t size)
{
	void *mapped = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	return mapped == MAP_FAILED ? NULL : mapped;
}

struct media_held *sinty_media_alloc_held(size_t size)
{
	return malloc(size);
}

struct media_slot *sinty_media_alloc_slots(size_t size)
{
	return malloc(size);
}

struct media_client *sinty_media_alloc_client(size_t size)
{
	return malloc(size);
}

int64_t *sinty_media_alloc_known(size_t size)
{
	return malloc(size);
}

struct media_session *sinty_media_alloc_session(size_t size)
{
	return malloc(size);
}

struct media_client **sinty_media_alloc_seats(size_t size)
{
	return calloc(1, size);
}

struct media_session *sinty_media_session(void *data)
{
	return data;
}

uint8_t *sinty_media_alloc_bytes(size_t size)
{
	return malloc(size);
}

struct media_service *sinty_media_alloc_service(size_t size)
{
	return malloc(size);
}

uint64_t sinty_media_pointer_value(const void *data)
{
	return (uintptr_t)data;
}
