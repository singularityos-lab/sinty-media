#ifndef SINTY_MEDIA_WIRE_H
#define SINTY_MEDIA_WIRE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

struct media_head {
	uint32_t kind;
	uint32_t size;
};

struct media_fragment {
	const uint8_t *data;
	size_t count;
};

struct media_message {
	uint32_t kind;
	uint8_t *body;
	size_t count;
	int fd;
};

struct media_open {
	uint32_t flags;
	struct media_fragment source;
	struct media_fragment filter;
};

struct media_play {
	uint32_t flags;
	uint64_t size;
	struct media_fragment filter;
};

struct media_data {
	uint64_t offset;
	struct media_fragment data;
};

struct media_control {
	uint32_t op;
	double value;
};

bool sinty_media_send(int fd, uint32_t kind, const struct media_fragment *parts,
	size_t count, int pass, bool nonblock);
bool sinty_media_receive(int fd, uint8_t *data, size_t capacity, struct media_message *out);
size_t sinty_media_split(const uint8_t *data, size_t size, struct media_fragment *out, size_t room);

bool sinty_media_decode_open(const uint8_t *data, size_t size, struct media_open *out);
bool sinty_media_decode_play(const uint8_t *data, size_t size, struct media_play *out);
bool sinty_media_decode_data(const uint8_t *data, size_t size, struct media_data *out);
bool sinty_media_decode_control(const uint8_t *data, size_t size, struct media_control *out);

bool sinty_media_send_packet(int fd, const struct media_head *head,
	const struct media_fragment *parts, size_t count, int pass, bool nonblock);
ssize_t sinty_media_recv_packet(int fd, uint8_t *data, size_t size, int *pass, int *truncated);

double sinty_media_double_bits(uint64_t bits);

#endif
