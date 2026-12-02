#include <stddef.h>
#include <stdlib.h>

struct media_connection *sinty_media_alloc_connection(size_t size)
{
	return malloc(size);
}

struct media_cached *sinty_media_alloc_cache(size_t size)
{
	return malloc(size);
}

struct media_source *sinty_media_alloc_source(size_t size)
{
	return malloc(size);
}

struct media_release *sinty_media_alloc_notice(size_t size)
{
	return malloc(size);
}
