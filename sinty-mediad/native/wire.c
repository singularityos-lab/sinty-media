#define _GNU_SOURCE
#include "wire.h"
#include <errno.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <unistd.h>

bool sinty_media_send_packet(int fd, const struct media_head *head,
	const struct media_fragment *parts, size_t count, int pass, bool nonblock)
{
	struct iovec iov[8] = { { (void *)head, sizeof *head } };
	for (size_t i = 0; i < count; i++)
		iov[i + 1] = (struct iovec){ (void *)parts[i].data, parts[i].count };
	struct msghdr msg = { .msg_iov = iov, .msg_iovlen = count + 1 };
	union {
		struct cmsghdr align;
		uint8_t bytes[CMSG_SPACE(sizeof(int))];
	} control;
	if (pass >= 0) {
		msg.msg_control = control.bytes;
		msg.msg_controllen = sizeof control.bytes;
		struct cmsghdr *cm = CMSG_FIRSTHDR(&msg);
		cm->cmsg_level = SOL_SOCKET;
		cm->cmsg_type = SCM_RIGHTS;
		cm->cmsg_len = CMSG_LEN(sizeof pass);
		memcpy(CMSG_DATA(cm), &pass, sizeof pass);
	}
	const int flags = MSG_NOSIGNAL | (nonblock ? MSG_DONTWAIT : 0);
	ssize_t n;
	do {
		n = sendmsg(fd, &msg, flags);
	} while (n < 0 && errno == EINTR);
	return n >= 0;
}

static int take_rights(struct msghdr *msg)
{
	struct cmsghdr *cm = CMSG_FIRSTHDR(msg);
	if (!cm || cm->cmsg_level != SOL_SOCKET || cm->cmsg_type != SCM_RIGHTS ||
		cm->cmsg_len < CMSG_LEN(sizeof(int)))
		return -1;
	const size_t count = (cm->cmsg_len - CMSG_LEN(0)) / sizeof(int);
	const uint8_t *data = CMSG_DATA(cm);
	int first;
	memcpy(&first, data, sizeof first);
	for (size_t i = 1; i < count; i++) {
		int fd;
		memcpy(&fd, data + i * sizeof fd, sizeof fd);
		close(fd);
	}
	return first;
}

ssize_t sinty_media_recv_packet(int fd, uint8_t *data, size_t size, int *pass, int *truncated)
{
	union {
		struct cmsghdr align;
		uint8_t bytes[CMSG_SPACE(sizeof(int) * 4)];
	} control;
	struct iovec iov = { data, size };
	struct msghdr msg = {
		.msg_iov = &iov, .msg_iovlen = 1,
		.msg_control = control.bytes, .msg_controllen = sizeof control.bytes,
	};
	ssize_t n;
	do {
		n = recvmsg(fd, &msg, MSG_CMSG_CLOEXEC);
	} while (n < 0 && errno == EINTR);
	if (n < 0)
		return n;
	*pass = take_rights(&msg);
	*truncated = (msg.msg_flags & MSG_TRUNC) != 0;
	return n;
}

double sinty_media_double_bits(uint64_t bits)
{
	double value;
	memcpy(&value, &bits, sizeof value);
	return value;
}
