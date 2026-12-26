// The whole surface between Swift and the browser.
#pragma once
#include <stdint.h>
#define JS(n) __attribute__((import_module("web"), import_name(#n))) extern
JS(tex) int32_t web_tex(int32_t format, int32_t w, int32_t h, int32_t depth, int32_t layers, int32_t mips, int32_t samples, int32_t usage);
JS(buf) int32_t web_buf(int32_t length, const void *_Nullable bytes, void *_Nullable shared);
JS(drop) void web_drop(int32_t id);
JS(kernel) int32_t web_kernel(const char *_Nonnull name);
JS(draws) int32_t web_draws(const char *_Nonnull vs, const char *_Nonnull fs, int32_t color, int32_t depth, int32_t samples, int32_t blend, int32_t src, int32_t dst);
JS(compute) void web_compute(void);
JS(pass) void web_pass(int32_t color, int32_t resolve, int32_t depth, double clearDepth);
JS(pipe) void web_pipe(int32_t id);
JS(depth) void web_depth(int32_t compare, int32_t write);
JS(view) void web_view(double x, double y, double w, double h);
JS(clip) void web_clip(int32_t x, int32_t y, int32_t w, int32_t h);
JS(setTex) void web_set_tex(int32_t fragment, int32_t index, int32_t id);
JS(setBuf) void web_set_buf(int32_t fragment, int32_t index, int32_t id, int32_t offset);
JS(setBytes) void web_set_bytes(int32_t fragment, int32_t index, const void *_Nonnull bytes, int32_t length);
JS(dispatch) void web_dispatch(int32_t threads, int32_t x, int32_t y, int32_t z, int32_t w, int32_t h, int32_t d);
JS(draw) void web_draw(int32_t type, int32_t start, int32_t count, int32_t index, int32_t offset);
JS(mips) void web_mips(int32_t id);
JS(end) void web_end(void);
JS(commit) void web_commit(int32_t ticket);
JS(canvas) int32_t web_canvas(int32_t *_Nonnull size);
JS(load) void web_load(int32_t ticket, const char *_Nonnull url);
JS(say) void web_say(int32_t what, double value, const char *_Nullable text);

typedef struct { void *_Nullable a, *_Nullable b; } CWebExecutor;
double cweb_seconds(void);
void cweb_start(void);   // take over Swift's task queue
int cweb_drain(void);    // run whatever Swift tasks are ready
