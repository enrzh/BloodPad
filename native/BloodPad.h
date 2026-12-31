#ifndef BLOODPAD_H
#define BLOODPAD_H
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Absolute UTF-8 paths, without terminator. NULL result indicates failure.
// Immutable snapshots own their data until bp_release (also accepts NULL).
typedef struct BPData BPData;
enum { BP_ID, BP_PATH, BP_NAME };
BPData *bp_scan(const uint8_t *root, size_t length);
uint64_t bp_count(const BPData *scan);
// Query with NULL, 0. Returns required byte count, no partial writes or NUL.
// Empty ID is valid. Invalid index/field returns zero.
uint64_t bp_read(const BPData *scan, uint64_t index, uint32_t field,
                 uint8_t *out, size_t capacity);

// Main thread. PNG is read as row 0, field BP_PNG of its own snapshot.
enum { BP_PNG = 3, BP_ENGLISH = 4 };
BPData *bp_icon(const uint8_t *path, size_t length);
void bp_release(BPData *data);

// Main thread. 0 rejects synchronously (no callback), 1 promises one
// completion on the main queue. Error text is borrowed for this call only.
typedef void (*BPCompletion)(void *context, int32_t success, const char *error);
int32_t bp_open(const uint8_t *path, size_t length, BPCompletion done, void *context);
// One retained task per root. Also accepts ~/Applications (optional).
// Release task and returned snapshot independently with bp_release.
BPData *bp_begin(const uint8_t *root, size_t length);
int32_t bp_ready(const BPData *task);
BPData *bp_result(const BPData *task);
// Main thread, 64 x 64 straight-alpha RGBA8 system symbol.
int32_t bp_symbol(uint32_t index, uint8_t *out, size_t capacity);
// Main thread, 128 x 128 straight-alpha sRGB RGBA8 app icon.
int32_t bp_pixels(const uint8_t *path, size_t length, uint8_t *out, size_t capacity);
// Main thread single-flight adapter to bp_open. State 0 pending, 1 OK, -1 failed.
int32_t bp_launch(const uint8_t *path, size_t length);
int32_t bp_launch_state(void);
// Forget any pending result without cancelling the system launch. Main thread only.
void bp_detach(void);
// Retained records use bp_count/read/release. NULL load = damaged or inaccessible.
BPData *bp_records(void);
void bp_add(BPData *, const uint8_t *, size_t, const uint8_t *, size_t, const uint8_t *, size_t);
int32_t bp_save(const BPData *, const uint8_t *, size_t);
BPData *bp_load(const uint8_t *, size_t);
int32_t bp_badge(int32_t classic);
int32_t bp_front(void);
void bp_panel(int32_t state);
int32_t bp_event(void);
int32_t bp_previous(void);
int32_t bp_active(void);
void bp_colors(uint8_t *, size_t);
BPData *bp_info(void);
uint64_t bp_seconds(void);
uint64_t bp_ticks(void);
void bp_measurement(uint64_t ns);
void bp_check(void);
BPData *bp_checked(void);
BPData *bp_decode(const uint8_t *, size_t);
int32_t bp_release_page(void);
#ifdef __cplusplus
}
#endif
#endif
