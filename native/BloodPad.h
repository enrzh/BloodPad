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
enum { BP_PNG = 3 };
BPData *bp_icon(const uint8_t *path, size_t length);
void bp_release(BPData *data);

// Main thread. 0 rejects synchronously (no callback), 1 promises one
// completion on the main queue. Error text is borrowed for this call only.
typedef void (*BPCompletion)(void *context, int32_t success, const char *error);
int32_t bp_open(const uint8_t *path, size_t length, BPCompletion done, void *context);
#ifdef __cplusplus
}
#endif
#endif
