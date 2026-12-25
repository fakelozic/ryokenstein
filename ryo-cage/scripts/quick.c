// Watches a film the way a browser does in a call: it answers at once, wants the mouse pointer by itself, and only looks
// at the newest buffer. Says what it got. For scripts/film.sh. Usage: quick SERIAL SECONDS
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <pipewire/pipewire.h>
#include <spa/buffer/meta.h>
#include <spa/param/video/format-utils.h>
#include <spa/pod/builder.h>
#include <stdio.h>
#include <stdlib.h>

#define ARROW(side) ((int)(sizeof(struct spa_meta_cursor) + sizeof(struct spa_meta_bitmap) + (side) * (side) * 4))

static struct pw_main_loop *loop;
static struct pw_stream *stream;
static unsigned pictures, alone, solid;
static struct spa_meta_cursor last;
static struct spa_rectangle size;

static void format(void *data, uint32_t id, const struct spa_pod *param)
{
	uint8_t space[1024];
	struct spa_pod_builder b = SPA_POD_BUILDER_INIT(space, sizeof(space));
	const struct spa_pod *params[2];

	(void)data;
	if (!param || id != SPA_PARAM_Format)
		return;
	params[0] = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
					       SPA_PARAM_BUFFERS_buffers, SPA_POD_CHOICE_RANGE_Int(8, 1, 32),
					       SPA_PARAM_BUFFERS_dataType, SPA_POD_CHOICE_FLAGS_Int(1 << SPA_DATA_DmaBuf | 1 << SPA_DATA_MemFd));
	params[1] = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamMeta, SPA_PARAM_Meta,
					       SPA_PARAM_META_type, SPA_POD_Id(SPA_META_Cursor),
					       SPA_PARAM_META_size, SPA_POD_CHOICE_RANGE_Int(ARROW(64), ARROW(1), ARROW(384)));
	pw_stream_update_params(stream, params, 2);
}

static void process(void *data)
{
	struct pw_buffer *b, *newest = NULL;
	struct spa_meta_cursor *c;

	(void)data;
	while ((b = pw_stream_dequeue_buffer(stream))) {
		if (newest)
			pw_stream_queue_buffer(stream, newest);
		newest = b;
	}
	if (!newest)
		return;
	if (newest->buffer->datas[0].chunk->flags & SPA_CHUNK_FLAG_CORRUPTED)
		alone++;
	else
		pictures++;
	c = spa_buffer_find_meta_data(newest->buffer, SPA_META_Cursor, sizeof(*c));
	if (c && spa_meta_cursor_is_valid(c)) {
		last = *c;
		if (c->bitmap_offset) {
			const struct spa_meta_bitmap *look = SPA_PTROFF(c, c->bitmap_offset, struct spa_meta_bitmap);
			const uint32_t *px = SPA_PTROFF(look, look->offset, uint32_t);
			size = look->size;
			solid = 0;
			for (uint32_t i = 0; i < size.width * size.height; i++)
				solid += px[i] >> 24 == 255;
		}
	}
	pw_stream_queue_buffer(stream, newest);
}

static const struct pw_stream_events events = { PW_VERSION_STREAM_EVENTS, .param_changed = format, .process = process };

// The kinds of memory that the first card here can read.
static int kinds(EGLuint64KHR *to, int most)
{
	PFNEGLQUERYDEVICESEXTPROC devices = (PFNEGLQUERYDEVICESEXTPROC)eglGetProcAddress("eglQueryDevicesEXT");
	PFNEGLQUERYDMABUFMODIFIERSEXTPROC modifiers = (PFNEGLQUERYDMABUFMODIFIERSEXTPROC)eglGetProcAddress("eglQueryDmaBufModifiersEXT");
	EGLDeviceEXT all[8];
	EGLint count = 0, n = 0;

	if (!devices || !modifiers || !devices(8, all, &count))
		return 0;
	for (int i = 0; i < count && n == 0; i++) {
		EGLDisplay d = eglGetPlatformDisplay(EGL_PLATFORM_DEVICE_EXT, all[i], NULL);
		if (d == EGL_NO_DISPLAY || !eglInitialize(d, NULL, NULL))
			continue;
		if (!modifiers(d, 0x34325258, most, to, NULL, &n))
			n = 0;
		eglTerminate(d);
	}
	return n;
}

static void over(void *data, uint64_t times)
{
	(void)data;
	(void)times;
	pw_main_loop_quit(loop);
}

int main(int argc, char **argv)
{
	uint8_t space[4096];
	EGLuint64KHR list[128];
	int n;
	struct spa_pod_builder b = SPA_POD_BUILDER_INIT(space, sizeof(space));
	struct spa_pod_frame f, choice;
	const struct spa_pod *params[1];
	struct timespec end = { 0 };

	if (argc != 3)
		return 2;
	end.tv_sec = atoi(argv[2]);
	n = kinds(list, 128);
	if (n == 0) {
		puts("quick: the card has no memory to share");
		return 1;
	}
	pw_init(NULL, NULL);
	loop = pw_main_loop_new(NULL);
	stream = pw_stream_new_simple(pw_main_loop_get_loop(loop), "quick",
				      pw_properties_new(PW_KEY_MEDIA_TYPE, "Video", PW_KEY_MEDIA_CATEGORY, "Capture", PW_KEY_TARGET_OBJECT, argv[1], NULL), &events, NULL);
	// Memory in the card, of a kind that is still to be chosen.
	spa_pod_builder_push_object(&b, &f, SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat);
	spa_pod_builder_add(&b, SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video), SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
			    SPA_FORMAT_VIDEO_format, SPA_POD_Id(SPA_VIDEO_FORMAT_BGRx), 0);
	spa_pod_builder_prop(&b, SPA_FORMAT_VIDEO_modifier, SPA_POD_PROP_FLAG_MANDATORY | SPA_POD_PROP_FLAG_DONT_FIXATE);
	spa_pod_builder_push_choice(&b, &choice, SPA_CHOICE_Enum, 0);
	spa_pod_builder_long(&b, (int64_t)list[0]);
	for (int i = 0; i < n; i++)
		spa_pod_builder_long(&b, (int64_t)list[i]);
	spa_pod_builder_pop(&b, &choice);
	params[0] = spa_pod_builder_pop(&b, &f);
	pw_stream_connect(stream, PW_DIRECTION_INPUT, PW_ID_ANY, PW_STREAM_FLAG_AUTOCONNECT, params, 1);
	pw_loop_update_timer(pw_main_loop_get_loop(loop), pw_loop_add_timer(pw_main_loop_get_loop(loop), over, NULL), &end, NULL, false);
	pw_main_loop_run(loop);
	printf("quick: %s pictures, %s of the pointer alone, at %d %d, clicks at %d %d, %ux%u, %s\n", pictures ? "some" : "no", alone ? "some" : "none",
	       last.position.x, last.position.y, last.hotspot.x, last.hotspot.y, size.width, size.height, solid ? "to be seen" : "clear");
	pw_stream_destroy(stream);
	pw_main_loop_destroy(loop);
	return 0;
}
