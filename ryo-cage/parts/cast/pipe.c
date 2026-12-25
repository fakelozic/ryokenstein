#include "pipe.h"

#include <errno.h>
#include <stdlib.h>
#include <pipewire/pipewire.h>
#include <spa/buffer/meta.h>
#include <spa/param/video/format-utils.h>
#include <spa/pod/builder.h>
#include <spa/pod/dynamic.h>

#define MOST_NEWS 16
// How much a pointer of so many pixels needs. The largest is the largest that Chrome takes.
#define ARROW(side) ((int)(sizeof(struct spa_meta_cursor) + sizeof(struct spa_meta_bitmap) + (side) * (side) * 4))

struct slot {
	struct pw_buffer *buffer;
	void *its;
	bool taken;
};

struct ryo_pipe {
	const struct ryo_calls *calls;
	void *who;
	struct pw_loop *loop;
	struct pw_context *context;
	struct pw_core *core;
	struct pw_stream *stream;
	struct spa_hook on_core, on_stream;
	bool told, running, over;
	uint64_t count;
	// As many as PipeWire ever gives one stream.
	struct slot slots[64];
};

static void end(struct ryo_pipe *q, const char *why)
{
	if (q->over)
		return;
	q->over = true;
	q->calls->broken(q->who, why);
}

static void core_error(void *data, uint32_t id, int seq, int res, const char *message)
{
	(void)seq;
	if (id == PW_ID_CORE)
		end(data, res == -EPIPE ? "PipeWire ended" : message);
}

static const struct pw_core_events core_events = {
	PW_VERSION_CORE_EVENTS,
	.error = core_error,
};

static void state_changed(void *data, enum pw_stream_state old, enum pw_stream_state state, const char *error)
{
	struct ryo_pipe *q = data;
	const bool running = state == PW_STREAM_STATE_STREAMING;

	if (q->over)
		return;
	if (state == PW_STREAM_STATE_ERROR || (state == PW_STREAM_STATE_UNCONNECTED && old != PW_STREAM_STATE_UNCONNECTED)) {
		end(q, error ? error : "PipeWire let go of it");
		return;
	}
	if (state == PW_STREAM_STATE_PAUSED && !q->told) {
		q->told = true;
		q->calls->ready(q->who, pw_stream_get_node_id(q->stream),
				pw_properties_get_uint64(pw_stream_get_properties(q->stream), PW_KEY_OBJECT_SERIAL, 0));
	}
	if (running != q->running) {
		q->running = running;
		q->calls->watched(q->who, running);
	}
}

static void param_changed(void *data, uint32_t id, const struct spa_pod *param)
{
	struct ryo_pipe *q = data;
	struct spa_video_info_raw raw = { 0 };
	const struct spa_pod_prop *kinds;
	const uint64_t *values = NULL;
	uint32_t count = 0;

	if (q->over || !param || id != SPA_PARAM_Format || spa_format_video_raw_parse(param, &raw) < 0)
		return;
	kinds = spa_pod_find_prop(param, NULL, SPA_FORMAT_VIDEO_modifier);
	if (kinds && SPA_POD_CHOICE_VALUE_TYPE(&kinds->value) == SPA_TYPE_Long && SPA_POD_CHOICE_VALUE_SIZE(&kinds->value) == sizeof(uint64_t)) {
		values = SPA_POD_CHOICE_VALUES(&kinds->value);
		count = SPA_POD_CHOICE_N_VALUES(&kinds->value);
	}
	q->calls->agreed(q->who, raw.size.width, raw.size.height, values, count,
			 !kinds || !(kinds->flags & SPA_POD_PROP_FLAG_DONT_FIXATE), raw.max_framerate.num, raw.max_framerate.denom);
}

static void add_buffer(void *data, struct pw_buffer *buffer)
{
	struct ryo_pipe *q = data;
	struct spa_buffer *b = buffer->buffer;
	struct ryo_memory m = { 0 };
	struct slot *slot = NULL;
	const bool card = b->n_datas > 0 && (b->datas[0].type & (1u << SPA_DATA_DmaBuf));

	buffer->user_data = NULL;
	if (q->over)
		return;
	for (size_t i = 0; i < SPA_N_ELEMENTS(q->slots) && !slot; i++)
		if (!q->slots[i].buffer)
			slot = &q->slots[i];
	if (!slot || b->n_datas == 0 || !(card || (b->datas[0].type & (1u << SPA_DATA_MemFd)))) {
		end(q, "it wants memory that we don't have");
		return;
	}
	slot->its = q->calls->make(q->who, card, &m);
	if (!slot->its)
		return;
	slot->buffer = buffer;
	slot->taken = false;
	buffer->user_data = slot;
	for (uint32_t i = 0; i < b->n_datas; i++) {
		struct spa_data *d = &b->datas[i];
		const uint32_t p = SPA_MIN(i, m.planes - 1);
		d->type = card ? SPA_DATA_DmaBuf : SPA_DATA_MemFd;
		d->flags = card ? SPA_DATA_FLAG_READABLE : SPA_DATA_FLAG_READABLE | SPA_DATA_FLAG_MAPPABLE;
		d->fd = m.fds[p];
		d->mapoffset = 0;
		d->data = NULL;
		d->maxsize = i > 0 ? 0 : m.size;
		d->chunk->offset = m.offsets[p];
		d->chunk->stride = (int32_t)m.strides[p];
		d->chunk->size = d->maxsize;
		d->chunk->flags = SPA_CHUNK_FLAG_NONE;
	}
}

static void remove_buffer(void *data, struct pw_buffer *buffer)
{
	struct ryo_pipe *q = data;
	struct slot *slot = buffer->user_data;

	if (!slot)
		return;
	buffer->user_data = NULL;
	slot->buffer = NULL;
	slot->taken = false;
	q->calls->drop(q->who, slot->its);
}

// So that we are woken when a buffer comes back.
static void process(void *data)
{
	(void)data;
}

static const struct pw_stream_events stream_events = {
	PW_VERSION_STREAM_EVENTS,
	.state_changed = state_changed,
	.param_changed = param_changed,
	.add_buffer = add_buffer,
	.remove_buffer = remove_buffer,
	.process = process,
};

struct ryo_pipe *ryo_pipe_open(const struct ryo_calls *calls, void *who, const char *title)
{
	struct ryo_pipe *q = calloc(1, sizeof(*q));

	if (!q)
		return NULL;
	q->calls = calls;
	q->who = who;
	pw_init(NULL, NULL);
	q->loop = pw_loop_new(NULL);
	if (q->loop) {
		pw_loop_enter(q->loop);
		q->context = pw_context_new(q->loop, NULL, 0);
	}
	if (q->context)
		q->core = pw_context_connect(q->context, NULL, 0);
	if (q->core) {
		pw_core_add_listener(q->core, &q->on_core, &core_events, q);
		q->stream = pw_stream_new(q->core, "ryo-cast", pw_properties_new(PW_KEY_NODE_DESCRIPTION, title, PW_KEY_MEDIA_NAME, title, NULL));
	}
	if (!q->stream) {
		ryo_pipe_close(q);
		return NULL;
	}
	pw_stream_add_listener(q->stream, &q->on_stream, &stream_events, q);
	return q;
}

void ryo_pipe_close(struct ryo_pipe *q)
{
	q->over = true;
	if (q->stream)
		pw_stream_destroy(q->stream);
	if (q->core) {
		spa_hook_remove(&q->on_core);
		pw_core_disconnect(q->core);
	}
	if (q->context)
		pw_context_destroy(q->context);
	if (q->loop) {
		pw_loop_leave(q->loop);
		pw_loop_destroy(q->loop);
	}
	pw_deinit();
	free(q);
}

int ryo_pipe_fd(struct ryo_pipe *q)
{
	return pw_loop_get_fd(q->loop);
}

void ryo_pipe_turn(struct ryo_pipe *q)
{
	while (pw_loop_iterate(q->loop, 0) > 0 && !q->over)
		;
}

static const struct spa_pod *offer(struct spa_pod_builder *b, uint32_t w, uint32_t h, uint32_t mhz, const uint64_t *kinds, uint32_t count, bool settled)
{
	struct spa_pod_frame object, choice;
	const struct spa_rectangle size = SPA_RECTANGLE(w, h);
	const struct spa_fraction none = SPA_FRACTION(0, 1), most = SPA_FRACTION(mhz, 1000);

	spa_pod_builder_push_object(b, &object, SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat);
	spa_pod_builder_add(b,
			    SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
			    SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
			    SPA_FORMAT_VIDEO_format, SPA_POD_Id(SPA_VIDEO_FORMAT_BGRx),
			    SPA_FORMAT_VIDEO_size, SPA_POD_Rectangle(&size),
			    // A picture comes when there is something new, and not oftener than whoever watches wants one.
			    SPA_FORMAT_VIDEO_framerate, SPA_POD_Fraction(&none),
			    SPA_FORMAT_VIDEO_maxFramerate, SPA_POD_CHOICE_RANGE_Fraction(&most, &none, &most), 0);
	if (count > 0) {
		spa_pod_builder_prop(b, SPA_FORMAT_VIDEO_modifier, SPA_POD_PROP_FLAG_MANDATORY | (settled ? 0 : SPA_POD_PROP_FLAG_DONT_FIXATE));
		if (settled) {
			spa_pod_builder_long(b, (int64_t)kinds[0]);
		} else {
			spa_pod_builder_push_choice(b, &choice, SPA_CHOICE_Enum, 0);
			// The one that is best comes twice: that is how a choice is written.
			spa_pod_builder_long(b, (int64_t)kinds[0]);
			for (uint32_t i = 0; i < count; i++)
				spa_pod_builder_long(b, (int64_t)kinds[i]);
			spa_pod_builder_pop(b, &choice);
		}
	}
	return spa_pod_builder_pop(b, &object);
}

bool ryo_pipe_offer(struct ryo_pipe *q, uint32_t w, uint32_t h, uint32_t mhz, const uint64_t *one, const uint64_t *modifiers, uint32_t count)
{
	struct spa_pod_dynamic_builder b[3];
	const struct spa_pod *offers[3];
	uint32_t n = 0;
	int res;

	// Each has its own, as one that grows moves what is in it.
	for (int i = 0; i < 3; i++)
		spa_pod_dynamic_builder_init(&b[i], NULL, 0, 4096);
	if (one)
		offers[n] = offer(&b[n].b, w, h, mhz, one, 1, true), n++;
	if (count > 0)
		offers[n] = offer(&b[n].b, w, h, mhz, modifiers, count, false), n++;
	offers[n] = offer(&b[n].b, w, h, mhz, NULL, 0, false), n++;
	res = 0;
	for (uint32_t i = 0; i < n; i++)
		if (!offers[i])
			res = -ENOMEM;
	if (res == 0 && pw_stream_get_state(q->stream, NULL) == PW_STREAM_STATE_UNCONNECTED)
		res = pw_stream_connect(q->stream, PW_DIRECTION_OUTPUT, PW_ID_ANY, PW_STREAM_FLAG_DRIVER | PW_STREAM_FLAG_ALLOC_BUFFERS, offers, n);
	else if (res == 0)
		res = pw_stream_update_params(q->stream, offers, n);
	for (int i = 0; i < 3; i++)
		spa_pod_dynamic_builder_clean(&b[i]);
	return res >= 0;
}

bool ryo_pipe_agree(struct ryo_pipe *q, uint32_t w, uint32_t h, uint32_t planes, bool arrow)
{
	uint8_t space[2048];
	struct spa_pod_builder b = SPA_POD_BUILDER_INIT(space, sizeof(space));
	struct spa_pod_frame f;
	const struct spa_pod *params[4];

	spa_pod_builder_push_object(&b, &f, SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers);
	// Whoever packs the pictures into a film keeps some of them for a while.
	spa_pod_builder_add(&b,
			    SPA_PARAM_BUFFERS_buffers, SPA_POD_CHOICE_RANGE_Int(4, 2, 8),
			    SPA_PARAM_BUFFERS_blocks, SPA_POD_Int(planes ? (int)planes : 1),
			    SPA_PARAM_BUFFERS_dataType, SPA_POD_CHOICE_FLAGS_Int(1 << (planes ? SPA_DATA_DmaBuf : SPA_DATA_MemFd)), 0);
	if (!planes)
		spa_pod_builder_add(&b,
				    SPA_PARAM_BUFFERS_size, SPA_POD_Int((int)(w * h * 4)),
				    SPA_PARAM_BUFFERS_stride, SPA_POD_Int((int)(w * 4)), 0);
	params[0] = spa_pod_builder_pop(&b, &f);
	params[1] = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamMeta, SPA_PARAM_Meta,
					       SPA_PARAM_META_type, SPA_POD_Id(SPA_META_Header),
					       SPA_PARAM_META_size, SPA_POD_Int(sizeof(struct spa_meta_header)));
	params[2] = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamMeta, SPA_PARAM_Meta,
					       SPA_PARAM_META_type, SPA_POD_Id(SPA_META_VideoDamage),
					       SPA_PARAM_META_size, SPA_POD_CHOICE_RANGE_Int(
						       sizeof(struct spa_meta_region) * MOST_NEWS, sizeof(struct spa_meta_region),
						       sizeof(struct spa_meta_region) * MOST_NEWS));
	if (arrow)
		params[3] = spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_ParamMeta, SPA_PARAM_Meta,
						       SPA_PARAM_META_type, SPA_POD_Id(SPA_META_Cursor),
						       SPA_PARAM_META_size, SPA_POD_CHOICE_RANGE_Int(ARROW(256), ARROW(1), ARROW(384)));
	return pw_stream_update_params(q->stream, params, arrow ? 4 : 3) >= 0;
}

static struct slot *slot_of(struct ryo_pipe *q, void *its)
{
	for (size_t i = 0; i < SPA_N_ELEMENTS(q->slots); i++)
		if (q->slots[i].buffer && q->slots[i].taken && q->slots[i].its == its)
			return &q->slots[i];
	return NULL;
}

void *ryo_pipe_take(struct ryo_pipe *q)
{
	struct pw_buffer *buffer = q->running && !q->over ? pw_stream_dequeue_buffer(q->stream) : NULL;
	struct slot *slot;

	if (!buffer)
		return NULL;
	slot = buffer->user_data;
	if (!slot) {
		pw_stream_return_buffer(q->stream, buffer);
		return NULL;
	}
	slot->taken = true;
	return slot->its;
}

// Always with its picture. Whoever watches may skip buffers when they come fast, and would miss the one with the new
// picture in it. A pointer that isn't there is a clear pixel: for "none", some leave it where it was.
static bool point(struct spa_buffer *b, const struct ryo_arrow *a)
{
	struct spa_meta *meta = spa_buffer_find_meta(b, SPA_META_Cursor);
	struct spa_meta_cursor *c;
	struct spa_meta_bitmap *look;
	uint32_t *to, times = 1;

	if (!meta || meta->size < (uint32_t)ARROW(1))
		return false;
	// One that is too large gets smaller.
	while (a->over && ARROW(0) + (uint64_t)(a->w / times) * (a->h / times) * 4 > meta->size)
		times++;
	c = meta->data;
	*c = (struct spa_meta_cursor){
		.id = 1,
		.position = SPA_POINT(a->x, a->y),
		.hotspot = SPA_POINT(a->over ? a->tip_x / (int32_t)times : 0, a->over ? a->tip_y / (int32_t)times : 0),
		.bitmap_offset = sizeof(*c),
	};
	look = SPA_PTROFF(c, c->bitmap_offset, struct spa_meta_bitmap);
	*look = (struct spa_meta_bitmap){
		.format = SPA_VIDEO_FORMAT_BGRA,
		.size = SPA_RECTANGLE(a->over ? SPA_MAX(a->w / times, 1u) : 1, a->over ? SPA_MAX(a->h / times, 1u) : 1),
		.offset = sizeof(*look),
	};
	look->stride = (int32_t)look->size.width * 4;
	to = SPA_PTROFF(look, look->offset, uint32_t);
	to[0] = 0;
	if (a->over)
		for (uint32_t y = 0; y < look->size.height; y++)
			for (uint32_t x = 0; x < look->size.width; x++)
				to[y * look->size.width + x] = a->pixels[y * times * a->w + x * times];
	return true;
}

void ryo_pipe_show(struct ryo_pipe *q, void *its, uint64_t at, const struct ryo_rect *news, uint32_t count, const struct ryo_arrow *arrow)
{
	struct slot *slot = slot_of(q, its);
	struct spa_buffer *b;
	struct spa_meta_header *header;
	struct spa_meta *damage;
	struct spa_meta_region *r;
	struct ryo_rect around;

	if (!slot)
		return;
	b = slot->buffer->buffer;
	if (!(arrow && point(b, arrow)) && !news) {
		ryo_pipe_put_back(q, its);
		return;
	}
	header = spa_buffer_find_meta_data(b, SPA_META_Header, sizeof(*header));
	if (header)
		*header = (struct spa_meta_header){ .pts = (int64_t)at, .seq = q->count };
	q->count++;
	damage = spa_buffer_find_meta(b, SPA_META_VideoDamage);
	if (damage) {
		const uint32_t room = damage->size / sizeof(*r);
		uint32_t i = 0;
		if (count > room && room > 0) {
			// One around all of them.
			struct ryo_rect all = news[0];
			for (i = 1; i < count; i++) {
				const int32_t right = SPA_MAX(all.x + all.w, news[i].x + news[i].w), low = SPA_MAX(all.y + all.h, news[i].y + news[i].h);
				all.x = SPA_MIN(all.x, news[i].x);
				all.y = SPA_MIN(all.y, news[i].y);
				all.w = right - all.x;
				all.h = low - all.y;
			}
			around = all;
			news = &around;
			count = 1;
		}
		i = 0;
		spa_meta_for_each(r, damage) {
			// An empty one is the end.
			r->region = i < count ? SPA_REGION(news[i].x, news[i].y, (uint32_t)news[i].w, (uint32_t)news[i].h) : SPA_REGION(0, 0, 0, 0);
			if (i++ == count)
				break;
		}
	}
	// "Corrupted" is how one says that only what comes with it is to be looked at.
	b->datas[0].chunk->flags = news ? SPA_CHUNK_FLAG_NONE : SPA_CHUNK_FLAG_CORRUPTED;
	b->datas[0].chunk->size = news ? b->datas[0].maxsize : 0;
	slot->taken = false;
	pw_stream_queue_buffer(q->stream, slot->buffer);
}

void ryo_pipe_put_back(struct ryo_pipe *q, void *its)
{
	struct slot *slot = slot_of(q, its);

	if (!slot)
		return;
	slot->taken = false;
	pw_stream_return_buffer(q->stream, slot->buffer);
}
