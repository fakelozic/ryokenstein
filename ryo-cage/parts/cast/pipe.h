// One film into PipeWire. In C, because most of PipeWire is written in its header files. All of it happens in
// the thread that calls these, and `ryo_calls` are only called from inside of them. See pipe.zig.
#ifndef RYO_PIPE_H
#define RYO_PIPE_H
#include <stdbool.h>
#include <stdint.h>

#define RYO_PLANES 4

struct ryo_memory {
	uint32_t planes;
	// How much it is. For memory in the card nobody but the card knows; some look at it all the same.
	uint32_t size;
	int32_t fds[RYO_PLANES];
	uint32_t offsets[RYO_PLANES];
	uint32_t strides[RYO_PLANES];
};

struct ryo_rect {
	int32_t x, y, w, h;
};

// The mouse pointer. `pixels`: blue, green, red and how solid, multiplied by it.
struct ryo_arrow {
	bool over;
	int32_t x, y, tip_x, tip_y;
	uint32_t w, h;
	const uint32_t *pixels;
};

struct ryo_calls {
	// Apps can find it from now on.
	void (*ready)(void *who, uint32_t node, uint64_t serial);
	// Somebody watches, or nobody does.
	void (*watched)(void *who, bool on);
	// What the two sides agreed on. `modifiers`: kinds of memory in the card that both can use, none for plain memory.
	// `settled`: one was chosen already.
	void (*agreed)(void *who, uint32_t w, uint32_t h, const uint64_t *modifiers, uint32_t count, bool settled, uint32_t most_num, uint32_t most_denom);
	// A buffer is needed. What it returns is what `ryo_pipe_take` gives back; null: there is none.
	void *(*make)(void *who, bool card, struct ryo_memory *memory);
	void (*drop)(void *who, void *buffer);
	// It is over, and why.
	void (*broken)(void *who, const char *why);
};

struct ryo_pipe;

// Null: there is no PipeWire.
struct ryo_pipe *ryo_pipe_open(const struct ryo_calls *calls, void *who, const char *title);
void ryo_pipe_close(struct ryo_pipe *q);
int ryo_pipe_fd(struct ryo_pipe *q);
void ryo_pipe_turn(struct ryo_pipe *q);
// What can be had, the best first: memory in the card of the kind `one`, of any of `modifiers`, plain memory.
bool ryo_pipe_offer(struct ryo_pipe *q, uint32_t w, uint32_t h, uint32_t mhz, const uint64_t *one, const uint64_t *modifiers, uint32_t count);
// The buffers they are to be. `planes`: 0 for plain memory. `arrow`: the pointer comes with them.
bool ryo_pipe_agree(struct ryo_pipe *q, uint32_t w, uint32_t h, uint32_t planes, bool arrow);
// A buffer that nobody reads. Null: there is none now.
void *ryo_pipe_take(struct ryo_pipe *q);
// Shows it to who watches. `news` null: there is no picture in it, only the pointer is new.
void ryo_pipe_show(struct ryo_pipe *q, void *buffer, uint64_t at, const struct ryo_rect *news, uint32_t count, const struct ryo_arrow *arrow);
// Nothing came into it.
void ryo_pipe_put_back(struct ryo_pipe *q, void *buffer);
#endif
