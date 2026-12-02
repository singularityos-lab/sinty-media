#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <fcntl.h>
#include <gst/gst.h>
#include <sys/mman.h>

bool sinty_playfeed_is_eos(GstMessage *message)
{
	return GST_MESSAGE_TYPE(message) == GST_MESSAGE_EOS;
}

int sinty_playfeed_open(const char *path)
{
	return open(path, O_RDONLY | O_CLOEXEC);
}

const uint8_t *sinty_playfeed_map(int fd, size_t size)
{
	if (!size)
		return NULL;
	const void *data = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
	return data == MAP_FAILED ? NULL : data;
}

uint64_t sinty_playfeed_value_bits(double value)
{
	uint64_t bits;
	memcpy(&bits, &value, sizeof bits);
	return bits;
}
