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

// Additional search keys of a name, read like bp_read. Each starts with a newline: a Chinese, Japanese or
// Korean name without spaces, and its Latin reading from every syllable on (weixin, xin) with initials (wx, x).
// Zero for other names. Scans hold the same in BP_KEYS, including the Chinese names inside the bundle.
uint64_t bp_keys(const uint8_t *name, size_t length, uint8_t *out, size_t capacity);

// Main thread. PNG is read as row 0, field BP_PNG of its own snapshot.
enum { BP_PNG = 3, BP_ENGLISH = 4, BP_STAMP = 5, BP_KEYS = 6 };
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
// Fingerprint of a snapshot, independent of row order. Equal means unchanged, 0 only for NULL.
// Scans parse only new or changed bundles and can run in the background on every opening.
uint64_t bp_digest(const BPData *scan);
// The next scans read every bundle again.
void bp_forget(void);
// Main thread, 64 x 64 straight-alpha RGBA8 system symbol.
int32_t bp_symbol(uint32_t index, uint8_t *out, size_t capacity);
// Main thread, 128 x 128 straight-alpha sRGB RGBA8 app icon.
int32_t bp_pixels(const uint8_t *path, size_t length, uint8_t *out, size_t capacity);
// Same picture in side x side pixels, 16 to 512. Ask for the size that is drawn.
int32_t bp_tile(const uint8_t *path, size_t length, uint32_t side, uint8_t *out, size_t capacity);
// Main thread. Draws the tiles of these records (path, side as text) on all cores. The next bp_tile for each
// of them hands its picture out. Returns how many are ready and drops what was left of the last call.
uint64_t bp_tiles(const BPData *wanted);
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
// App icon of BloodPad itself. 0 ruby, 1 classic, 2 ruby solid, 3 classic solid.
// Applies to the running process. Returns 0 for unknown styles or missing files.
int32_t bp_badge(uint32_t style);
// Main thread, 128 x 128 straight-alpha sRGB RGBA8 preview of the same styles.
int32_t bp_badge_pixels(uint32_t style, uint8_t *out, size_t capacity);
// Main thread. Tracks a native context menu at the pointer until it closes.
// 0 dismissed, 1 open, 2 hide. Hiding is disabled when can_hide is 0.
// 100 + n is row n of bp_menu_moves.
int32_t bp_menu(int32_t can_hide);
// Main thread. Destinations for the next bp_menu only, as records: field 0 the label,
// field 1 "folder" for an existing folder or "new" for an app to start a folder with.
void bp_menu_moves(const BPData *rows);
int32_t bp_front(void);
// 1 shown, 0 hidden, -1 finished. Showing also keeps Settings… and, with
// Sparkle in the bundle, Check for Updates… in the app menu.
void bp_panel(int32_t state);
// Next signal: 0 none, 1 reopen, 2 focus lost, 3 Escape, 4 ⌘, in the panel, 5 Settings… in the app menu.
int32_t bp_event(void);
// Main thread. Opacity of the panel from 0 to 1. Below 0.05 clicks pass through.
void bp_fade(float alpha);
// Main thread. 0 releases the full-screen drawables of the hidden panel and unused heap
// pages, 1 restores the drawable size. Call 1 before the next frame.
void bp_surfaces(int32_t shown);
int32_t bp_previous(void);
int32_t bp_active(void);
void bp_colors(uint8_t *, size_t);
// 1 when the interface is English, 0 for German. Takes one language identifier such as
// "de-DE"; empty asks for the first preferred language of macOS. Only German gives 0.
int32_t bp_english(const uint8_t *preferred, size_t length);
BPData *bp_info(void);
uint64_t bp_seconds(void);
uint64_t bp_ticks(void);
void bp_measurement(uint64_t ns);
// Main thread. Asks Sparkle without a dialog if it is in the bundle, else BloodPadReleaseSource.
void bp_check(void);
// Main thread. 1 or 0 turns Sparkle's own daily check on or off, also before Sparkle has started.
// -1 changes nothing. Returns 1 if Sparkle does the daily check, plus 2 if it is switched on.
int32_t bp_daily(int32_t daily);
BPData *bp_checked(void);
BPData *bp_decode(const uint8_t *, size_t);
// Opens Sparkle's update dialog, else the release page.
int32_t bp_release_page(void);
// Main thread. Spotlight's ⌘Space, entry 64 of com.apple.symbolichotkeys. Change -1 only reads, 0 switches
// Spotlight's shortcut off, 1 on. Nothing is written if it is already so, other entries stay as they are.
// Change 1 leaves a shortcut on other keys alone and otherwise always makes macOS read the setting again.
// Returns 1 if Spotlight has ⌘Space, 0 if it is off or on other keys, -1 if the entry is unreadable or
// the change did not take effect, then try again. An empty location is the real setting, which only the
// app bundle of BloodPad reaches; tests pass the absolute path of a property list.
int32_t bp_spotlight(int32_t change, const uint8_t *location, size_t length);
// Main thread. Opens the keyboard page of System Settings.
int32_t bp_keyboard_settings(void);
#ifdef __cplusplus
}
#endif
#endif
