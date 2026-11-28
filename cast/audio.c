#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <pipewire/pipewire.h>
#include <spa/param/audio/format-utils.h>

struct node {
	struct pw_main_loop *loop;
	struct pw_stream *stream;
	struct spa_hook listener;
	int sink;
	int stride;
};

static void write_all(struct node *n, const uint8_t *data, size_t len)
{
	while (len > 0) {
		ssize_t w = write(STDOUT_FILENO, data, len);
		if (w < 0 && errno == EINTR)
			continue;
		if (w <= 0) {
			pw_main_loop_quit(n->loop);
			return;
		}
		data += w;
		len -= (size_t)w;
	}
}

static void on_process(void *data)
{
	struct node *n = data;
	struct pw_buffer *b = pw_stream_dequeue_buffer(n->stream);
	if (b == NULL)
		return;
	struct spa_data *d = &b->buffer->datas[0];
	if (d->data == NULL) {
		pw_stream_queue_buffer(n->stream, b);
		return;
	}
	if (n->sink) {
		uint32_t offset = SPA_MIN(d->chunk->offset, d->maxsize);
		uint32_t size = SPA_MIN(d->chunk->size, d->maxsize - offset);
		write_all(n, (uint8_t *)d->data + offset, size);
	} else {
		uint32_t frames = d->maxsize / n->stride;
		if (b->requested && b->requested < frames)
			frames = b->requested;
		size_t want = (size_t)frames * n->stride;
		ssize_t got = read(STDIN_FILENO, d->data, want);
		if (got == 0) {
			pw_main_loop_quit(n->loop);
			got = 0;
		}
		if (got < 0)
			got = 0;
		got -= got % n->stride;
		if ((size_t)got < want)
			memset((uint8_t *)d->data + got, 0, want - got);
		d->chunk->offset = 0;
		d->chunk->stride = n->stride;
		d->chunk->size = want;
	}
	pw_stream_queue_buffer(n->stream, b);
}

static void on_state(void *data, enum pw_stream_state old, enum pw_stream_state state, const char *error)
{
	struct node *n = data;
	if (!n->sink && (state == PW_STREAM_STATE_STREAMING || old == PW_STREAM_STATE_STREAMING)) {
		const char *line = state == PW_STREAM_STATE_STREAMING ? "streaming\n" : "idle\n";
		write_all(n, (const uint8_t *)line, strlen(line));
	}
	if (state == PW_STREAM_STATE_ERROR) {
		fprintf(stderr, "sinty-cast-audio: %s\n", error ? error : "stream error");
		pw_main_loop_quit(n->loop);
	}
}

static const struct pw_stream_events stream_events = {
	PW_VERSION_STREAM_EVENTS,
	.state_changed = on_state,
	.process = on_process,
};

static void on_stdin(void *data, int fd, uint32_t mask)
{
	struct node *n = data;
	(void)fd;
	if (mask & (SPA_IO_HUP | SPA_IO_ERR))
		pw_main_loop_quit(n->loop);
}

static void usage(void)
{
	fprintf(stderr, "usage: sinty-cast-audio sink|source --name NAME [--description TEXT] [--rate HZ] [--channels N]\n");
	exit(2);
}

int main(int argc, char **argv)
{
	if (argc < 2)
		usage();
	struct node n = { 0 };
	if (!strcmp(argv[1], "sink"))
		n.sink = 1;
	else if (strcmp(argv[1], "source"))
		usage();
	const char *name = NULL, *description = NULL;
	int rate = 48000, channels = 2;
	for (int i = 2; i < argc; i += 2) {
		if (i + 1 >= argc)
			usage();
		if (!strcmp(argv[i], "--name"))
			name = argv[i + 1];
		else if (!strcmp(argv[i], "--description"))
			description = argv[i + 1];
		else if (!strcmp(argv[i], "--rate"))
			rate = atoi(argv[i + 1]);
		else if (!strcmp(argv[i], "--channels"))
			channels = atoi(argv[i + 1]);
		else
			usage();
	}
	if (!name || rate < 8000 || rate > 192000 || channels < 1 || channels > 2)
		usage();
	n.stride = 2 * channels;

	pw_init(&argc, &argv);
	n.loop = pw_main_loop_new(NULL);
	char rate_text[16];
	snprintf(rate_text, sizeof(rate_text), "1/%d", rate);
	struct pw_properties *props = pw_properties_new(
		PW_KEY_MEDIA_CLASS, n.sink ? "Audio/Sink" : "Audio/Source",
		PW_KEY_NODE_NAME, name,
		PW_KEY_NODE_DESCRIPTION, description ? description : name,
		PW_KEY_NODE_RATE, rate_text,
		PW_KEY_NODE_VIRTUAL, "true",
		NULL);
	n.stream = pw_stream_new_simple(pw_main_loop_get_loop(n.loop), name, props, &stream_events, &n);
	if (n.stream == NULL) {
		fprintf(stderr, "sinty-cast-audio: no PipeWire connection\n");
		return 1;
	}
	if (!n.sink)
		fcntl(STDIN_FILENO, F_SETFL, fcntl(STDIN_FILENO, F_GETFL) | O_NONBLOCK);
	else
		pw_loop_add_io(pw_main_loop_get_loop(n.loop), STDIN_FILENO, SPA_IO_HUP | SPA_IO_ERR, false, on_stdin, &n);

	uint8_t buffer[1024];
	struct spa_pod_builder builder = SPA_POD_BUILDER_INIT(buffer, sizeof(buffer));
	struct spa_audio_info_raw info = {
		.format = SPA_AUDIO_FORMAT_S16_LE,
		.rate = rate,
		.channels = channels,
	};
	if (channels == 2) {
		info.position[0] = SPA_AUDIO_CHANNEL_FL;
		info.position[1] = SPA_AUDIO_CHANNEL_FR;
	} else {
		info.position[0] = SPA_AUDIO_CHANNEL_MONO;
	}
	const struct spa_pod *params[1] = { spa_format_audio_raw_build(&builder, SPA_PARAM_EnumFormat, &info) };
	if (pw_stream_connect(n.stream, n.sink ? PW_DIRECTION_INPUT : PW_DIRECTION_OUTPUT, PW_ID_ANY,
			PW_STREAM_FLAG_MAP_BUFFERS, params, 1) < 0) {
		fprintf(stderr, "sinty-cast-audio: cannot create %s\n", name);
		return 1;
	}
	fprintf(stderr, "sinty-cast-audio: %s %s at %d Hz, %d channels\n", n.sink ? "sink" : "source", name, rate, channels);
	pw_main_loop_run(n.loop);
	pw_stream_destroy(n.stream);
	pw_main_loop_destroy(n.loop);
	pw_deinit();
	return 0;
}
