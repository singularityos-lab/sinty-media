#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <signal.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#include <foundation/library.h>

static int unix_address(const uint8_t *path, size_t size, struct sockaddr_un *address)
{
	if (size >= sizeof address->sun_path) {
		errno = ENAMETOOLONG;
		return -1;
	}
	*address = (struct sockaddr_un){ .sun_family = AF_UNIX };
	memcpy(address->sun_path, path, size);
	return 0;
}

int sinty_media_connect(int fd, const uint8_t *path, size_t size)
{
	struct sockaddr_un address;
	if (unix_address(path, size, &address) < 0)
		return -1;
	return connect(fd, (struct sockaddr *)&address, sizeof address);
}

int sinty_media_bind(int fd, const uint8_t *path, size_t size)
{
	struct sockaddr_un address;
	if (unix_address(path, size, &address) < 0)
		return -1;
	return bind(fd, (struct sockaddr *)&address, sizeof address);
}

int sinty_media_unlink(const uint8_t *path)
{
	return unlink((const char *)path);
}

ssize_t sinty_media_executable(uint8_t *out, size_t size)
{
	return readlink("/proc/self/exe", (char *)out, size);
}

int sinty_media_no_new_privileges(void)
{
	return prctl(PR_SET_NO_NEW_PRIVS, 1UL, 0UL, 0UL, 0UL);
}

void sinty_media_ignore_children(void)
{
	struct sigaction action = { .sa_handler = SIG_IGN };
	sigemptyset(&action.sa_mask);
	sigaction(SIGCHLD, &action, NULL);
}

void sinty_media_exec_worker(const uint8_t *path, const uint8_t *flag, uint8_t *hex)
{
	char *argv[] = { "sinty-mediad", (char *)flag, (char *)hex, NULL };
	execv((const char *)path, argv);
}

void sinty_media_exit(int code)
{
	_exit(code);
}

ssize_t sinty_media_write_proc(const uint8_t *path, const fdn_string *value)
{
	int fd = open((const char *)path, O_WRONLY | O_CLOEXEC);
	if (fd < 0)
		return -1;
	ssize_t result = write(fd, value->data, value->length);
	close(fd);
	return result;
}
