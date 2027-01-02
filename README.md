# BloodPad

**A fast, native Launchpad replacement for macOS.** Open it, type a few letters, press Return. Your app is in front and BloodPad is gone.

BloodPad is written in Blood, with a thin Objective-C bridge to AppKit. No account, no telemetry, no background service: your layout stays on your Mac.

![BloodPad showing the default 7 × 5 grid with two folders](docs/screenshots/grid.png)

| Folders | Instant search |
| --- | --- |
| ![An open folder on a clear panel](docs/screenshots/folder.png) | ![Search results for "ma"](docs/screenshots/search.png) |
| **Your grid size, here 9 × 6** | **Appearance settings** |
| ![The same apps in a 9 × 6 grid](docs/screenshots/grid-9x6.png) | ![Appearance settings with grid size and title options](docs/screenshots/settings.png) |

<sub>Rendered by BloodPad's own Metal renderer at 1920 × 1080 points, with a demo layout of macOS system apps. The settings are a 1720 × 1160 pixel detail at 2x scale. The coloured background is BloodPad's built-in one; normally you see your own desktop, blurred. App names follow your system language.</sub>

## Features

- **Instant search.** Just start typing. Results include apps inside folders and match both localized and English names.
- **Folders.** Drop one app onto another to group them. Rename, reorder and page through folders in place.
- **Your grid size.** Choose 6 × 4, 7 × 5, 8 × 5 or 9 × 6, or set 4–12 columns and 3–8 rows yourself. Only the rows and columns change; the search field, the buttons and the top of the grid stay where they are.
- **Titles your way.** Hide app titles, or show them in 1 line, 2 lines or all lines.
- **Concentric selection.** A white selector frames the icon or folder at an even distance and follows its corners. It shows under the pointer and for the arrow keys, never covers the title, and never moves the grid.
- **Drag and drop.** Arrange apps freely, within a page or across pages.
- **Fluid paging.** Trackpad swipes, mouse wheel, page dots and arrow keys all work.
- **Full keyboard control.** Find and open any app without touching the mouse.
- **Hidden apps.** Right-click an app to keep it out of the grid and its folders. A search still finds it, half transparent and after all other results, and opens it like any other app.
- **Optional global shortcut.** ⌃⌥B or ⌃⌥P, or ⌘Space in place of Spotlight. All off by default.
- **Settings that look like macOS.** A frosted panel with a sidebar, grouped rows, switches and segmented controls. **Restore Defaults** resets the appearance page only.
- **Light and quick.** A 3.9 MB app. About 50 MB of memory while hidden, and next to no work while nothing moves. See [Performance](#performance).
- **English and German.** The interface is German if that is your first preferred language in macOS, and English otherwise.
- **Native feel.** System icons, window material and context menus, with support for Reduce Motion.

## Install

Requires a Mac with Apple Silicon and macOS 15 or later.

1. Download the DMG from the [latest release](https://github.com/enrzh/BloodPad/releases/latest).
2. Open it and drag **BloodPad.app** into **Applications**.
3. BloodPad is ad-hoc signed and not notarized by Apple, so macOS may block the first launch. If it does, allow it under **System Settings → Privacy & Security → Open Anyway**, or run `xattr -cr /Applications/BloodPad.app`.

### Build from source

You need the Xcode Command Line Tools, Blood 0.0.27 on your `PATH`, and the packages pinned in `package.lock` in your local Blood cache.

```sh
git clone https://github.com/enrzh/BloodPad.git
cd BloodPad
./bundle.sh
open .blood/build/BloodPad.app
```

`bundle.sh` also needs Sparkle 2.11.2, which is not in this repository. Unpack [Sparkle-2.11.2.tar.xz](https://github.com/sparkle-project/Sparkle/releases/tag/2.11.2) (SHA-256 `5bf1bedbee125ed4de7fa2499969976ba5bd8e2a5bd0c2e3a6ad8757178ac528`) anywhere and set `SPARKLE_DIR` to that folder. The default is `/Volumes/Predator/Developer/BloodPad/Sparkle/2.11.2`.

`bundle.sh` builds offline for size (`--opt s --lto full`), embeds Sparkle for Apple silicon in English and German, creates the icon set and signs the app ad hoc. It does not install, notarize or create a DMG.

## Using BloodPad

| To do this | Do that |
| --- | --- |
| Show BloodPad | Click its Dock icon or press your global shortcut |
| Hide BloodPad | Click its Dock icon again, press Escape, or click the background |
| Search | Start typing, even inside a folder |
| Open an app | Click it, or select it with the arrow keys and press Return |
| Change page | Swipe, scroll, click a dot, or press ⌘← / ⌘→ |
| Create or fill a folder | Hold an app over the middle of another for about half a second until it lights up, then release |
| Rename a folder | Open it and click its title. Return saves, Escape restores the old name |
| Take an app out of a folder | Drag it past the folder to the window edge and release it inside the window |
| Move an app to another page | Drag it to the left or right edge and pause there |
| Hide an app | Right-click it and choose **Hide from BloodPad** |
| Open settings | Press ⌘, or click the gear, or choose **BloodPad → Settings…** in the menu bar |
| Check for a new version | Choose **BloodPad → Check for Updates…** in the menu bar, or Settings → About & Updates |
| Open BloodPad with ⌘Space | Settings → General → Replace Spotlight (⌘Space). Press it again to close |
| Hide the gear | Settings → Appearance → Hide Settings button |
| Change the grid size | Settings → Appearance → Grid size: 6 × 4, 7 × 5 (default), 8 × 5, 9 × 6, or Custom with 4–12 columns and 3–8 rows. Windows smaller than 1078 × 790 points may show fewer |
| Hide app titles or give them more lines | Settings → Appearance → Show app titles, with 1 line, 2 lines or All lines |
| Go back one step | Press Escape |
| Quit | Settings → General → Quit |

Settings also let you restore hidden apps, rescan your apps and choose one of four icons for BloodPad itself. Folders exist only inside BloodPad; your app files are never changed. A folder dissolves when only one app is left in it.

## Performance

Measured on 1 January 2027 on a Mac mini (1080p, 1x scale, empty user folder, individual runs):

| Metric | 1.0 (3efa2b5) | 1.1 |
| --- | --- | --- |
| Memory, visible after launch | 94 MB | 87–89 MB |
| Memory, hidden | 68 MB | 43 MB |
| Memory, hidden after 12 openings | 67 MB | 44–45 MB |
| Open until the window shows something, median / max | 166 / 241 ms | 7 / 48 ms |
| Open until 90% opacity | 166 / 241 ms | 74 / 85 ms |
| Open until full opacity | 166 / 241 ms | 168 / 200 ms |

Memory is the physical footprint. Version 1.0 appears without a transition, 1.1 fades in. Timings track window visibility and opacity, not the first frame on the display. Retina displays need more memory. Search has a tested limit of 50 ms (95th percentile, 500 apps).

Size and work since 1.3.1, measured on 2 January 2027 on the same Mac (medians of 3 to 9 runs in turn, files already in the cache of macOS):

| Metric | 1.3.1 | Now |
| --- | --- | --- |
| BloodPad.app, sum of all files | 9.38 MB | 3.94 MB |
| Program, Sparkle | 1.80 MB, 2.29 MB | 1.52 MB, 0.99 MB |
| ZIP of the app | 6.87 MB | 2.54 MB |
| Start until the window shows something | 143 ms | 129 ms |
| Open again until the window shows something | 45 ms | 36 ms |
| Processor while open and at rest | 5.2 % | 0.1 % |
| Memory, visible after launch | 95 MB | 73 MB |
| Memory, hidden | 46 MB | 53 MB |
| Scan the 57 apps in `/System/Applications` | 31 ms | 7 ms |
| Draw and upload the 41 icons of a page | 32 ms | 12 ms |
| Build one frame while paging | 0.07 ms | 0.08 ms |

An open BloodPad asks the display for frames only while something moves. Drawing on several threads leaves a few more megabytes of unused heap behind while it is hidden. Blood 0.0.30 passes every check too, but its program is 5 % larger and no faster, so the project stays on 0.0.27.

## Development

Run every check before you commit:

```sh
./scripts/verify.sh
```

It runs the native tests, `blood check`, all Blood tests and an offline build in a fresh folder, then moves that folder to the Trash. It exits with 0 only if everything passed, including the cleanup. By default it expects an existing `/Volumes/Predator/Caches/tmp`; set `VERIFY_TMP` to use another folder. Tests never launch or scan your installed apps.

Project rules are in [LEITPLANKEN.md](LEITPLANKEN.md) and the original brief is in [PLAN.md](PLAN.md), both in German.

### Architecture

| Path | Role |
| --- | --- |
| `src/main.blood` | Window and event loop, background scans |
| `src/desktop.blood` | Grid, toolbar and page dots |
| `src/labels.blood` | Width and line breaks of app and folder titles |
| `src/launcher.blood` | Search field, selection, clicks and messages |
| `src/catalog.blood` | App list, duplicates, sorting and search ranking |
| `src/icons.blood` | Icon loading and cache |
| `src/folders.blood`, `src/drag.blood` | Folders, drag and drop |
| `src/motion.blood` | Paging and transitions |
| `src/preferences.blood`, `src/settings.blood` | Stored settings and the settings panel |
| `src/language.blood` | English and German interface texts |
| `src/macos.blood` | Blood side of the native bridge |
| `native/` | Objective-C bridge to public macOS APIs |

- **Scanning.** BloodPad reads `/Applications`, `/System/Applications` and, if present, `~/Applications`. Menu bar apps you installed are listed; background-only apps and the hidden helpers of macOS are not. Each opening compares inode, modification time and size in the background and reads only new or changed bundles. The grid is never replaced while you drag, rename, swipe or launch. **Rescan** reads everything again.
- **Identity.** Apps are keyed by bundle ID, or by exact path if there is none. Of several copies, the lexicographically smallest path wins. An app without an ID gets a new key when it moves.
- **Search.** Prefix matches come before partial matches. Common Latin accents are ignored; full Unicode normalization and locale-aware sorting are not implemented.
- **Icon cache.** 6 MB at 1x and 24 MB at 2x. Visible icons are never evicted and may exceed the limit. Neighbouring pages load while idle. Hiding keeps only the first page, and the drawing surfaces are released half a second later.
- **Language.** Texts are written in German in the source and translated when shown; a new one needs its English entry in `src/language.blood`. The context menu has both languages in `native/BloodPad.m`. Folder names are never translated.
- **Launching.** One request at a time. BloodPad stays open if a launch fails and hides if macOS has not answered after five seconds.
- **Paging.** One gesture turns at most one page. Dragging back before release cancels it, and momentum does not count. Mouse wheel steps count as one gesture until a 180 ms pause.

### Settings file

Settings are written atomically to `~/Library/Application Support/BloodPad/settings.plist`.

- `BloodPad1` is the basic format, `BloodPad2` adds the app order and `BloodPad3` adds folders. All three remain readable, but older versions of BloodPad may not read newer formats.
- A hidden settings button is stored as the extension record `settings-button`, `v1`, `hidden`. Without it the button is shown.
- Hidden titles are stored as `titles`, `v1`, `hidden`, and their lines as `title-lines`, `v1`, `2` or `all`. Without these records titles are shown in one line.
- A grid size other than 7 × 5 is stored as `grid-size`, `v1`, `9x6`, or `custom 10x7` if it was set by hand. Sizes the settings don't offer are kept in the file, and the grid stays at 7 × 5.
- ⌘Space is stored as `command-space`, `v1`, `on`. While BloodPad owes Spotlight its shortcut, there is also `spotlight-shortcut`, `v1`, `restore`.
- Missing apps and unknown extension records are preserved.
- If the file is damaged or has an unknown version, BloodPad shows a warning and does not overwrite it. Back it up before repairing it by hand.

### Replacing Spotlight

The switch turns off Spotlight's own shortcut (entry 64 of `com.apple.symbolichotkeys`), lets the system helper `activateSettings -u` apply that and registers ⌘Space as a Carbon hotkey. It needs no extra permission. Only the switch of that entry changes, and not at all if Spotlight is already off or on other keys.

Quitting BloodPad does not bring Spotlight's shortcut back; turning the switch off does, if it was on before and still is ⌘Space. If you gave Spotlight other keys in the meantime, they stay as they are. **Turn it off before you delete BloodPad**, or switch Spotlight on again under System Settings → Keyboard → Keyboard Shortcuts → Spotlight. If macOS refuses a step, the settings say so and link to that page.

### Updates

BloodPad uses [Sparkle 2](https://sparkle-project.org). Versions up to 1.2.1 do not contain it and need one last manual download.

- **Feed.** Sparkle reads `https://enrzh.github.io/BloodPad/appcast.xml`, which is [`docs/appcast.xml`](docs/appcast.xml) served by GitHub Pages from `/docs` on `main`. It is fetched whenever you ask, and about once a day if **Check for updates daily** is on (off by default). No system profile is sent.
- **Your choice.** Nothing is downloaded or installed until you confirm it in the update dialog. The daily check never interrupts you: it puts a badge on the Dock icon, and the dialog opens when you choose **Check for Updates…**.
- **Settings.** **Check Now** under About & Updates asks the same feed without a dialog. **Check for updates daily** there turns Sparkle's daily check on or off.
- **Signatures.** Every update must carry an EdDSA signature matching `SUPublicEDKey` in `Info.plist`. The private key exists only in the maintainer's macOS Keychain.
- **Ad-hoc signing.** BloodPad has no Developer ID, so the EdDSA signature is the only proof of origin for an update. macOS may ask for permission to let BloodPad manage apps when it replaces itself, and privacy permissions may have to be granted again.

To publish a version, raise `version` in `bundle.sh` (Sparkle compares it with the feed), build the DMG and run:

```sh
./scripts/update-appcast.sh 1.2.2 path/to/BloodPad-1.2.2-macOS.dmg
```

It signs the DMG with the Keychain key and writes the entry. Upload exactly that DMG to the release first, then push the feed. Builds without Sparkle in the bundle can still use an HTTPS endpoint in the `BloodPadReleaseSource` key, returning one JSON object with `tag_name`, `draft`, `prerelease`, `html_url` and optionally `body`.

### Native bridge

Declared in [`native/BloodPad.h`](native/BloodPad.h). Input paths are absolute UTF-8 with an explicit length and no NUL, and must stay valid only for the duration of the call. `bp_begin` also accepts `~/Applications`.

| Call | Contract |
| --- | --- |
| `bp_scan` | Scans one root synchronously; call it on a worker. NULL for an invalid or unreadable root, an empty snapshot for no matches. Order is not guaranteed. |
| `bp_begin`, `bp_ready`, `bp_result` | Asynchronous scan of one root. The result is a separate snapshot, or NULL on failure. Release both the task and the snapshot. |
| `bp_count` | Number of rows. NULL returns 0. |
| `bp_read` | Field 0 bundle ID, 1 path, 2 localized name, 3 PNG (from `bp_icon`), 4 English or original name, 5 state stamp. Query the size with NULL and 0, then copy. A buffer that is too small stays untouched. 0 means an empty field or invalid access. |
| `bp_digest` | Fingerprint of a snapshot, independent of order. 0 only for NULL. |
| `bp_forget` | Drops remembered bundles so the next scans read everything again. |
| `bp_tile`, `bp_pixels` | Main thread. System icon as RGBA8 at the requested size, 16 to 512 pixels. `bp_pixels` is fixed at 128. |
| `bp_tiles` | Main thread. Draws the tiles of records with path and size on all cores, and `bp_tile` then hands each one out once. Returns how many are ready. |
| `bp_icon` | Main thread. System icon as PNG in row 0, field 3. NULL on failure. The pixel size is not guaranteed. |
| `bp_symbol` | Main thread. System symbol as 64 × 64 RGBA8. |
| `bp_open` | Main thread. 0 rejects without a callback. 1 promises exactly one callback on the main queue; keep the context valid until then. Error text is valid only during the callback. Success does not confirm that the app took focus. |
| `bp_spotlight` | Main thread. Reads (−1) or switches (0, 1) Spotlight's shortcut. 1 Spotlight has ⌘Space, 0 it is off or on other keys, −1 unreadable or without effect. The real setting only from the app bundle, otherwise a property list at the given path. |
| `bp_keyboard_settings` | Main thread. Opens the keyboard page of System Settings. |
| `bp_launch`, `bp_launch_state`, `bp_detach` | One launch at a time through `bp_open`. State 0 pending, 1 success, −1 failure. `bp_detach` forgets the pending result without cancelling the launch. |
| `bp_panel`, `bp_event`, `bp_previous`, `bp_active`, `bp_front` | Panel events in order, whether BloodPad is active, and the process IDs used to hand focus back. `bp_panel` also adds **Settings…** (⌘,) and, if Sparkle is in the bundle, **Check for Updates…** to the app menu. No global key monitors. |
| `bp_fade` | Main thread. Panel opacity from 0 to 1. Below 0.05, clicks pass through. |
| `bp_surfaces` | Main thread. 0 releases the drawing surfaces of the hidden panel, 1 restores them before the next frame. |
| `bp_menu` | Main thread. Shows the context menu at the pointer: 0 dismissed, 1 open, 2 hide. |
| `bp_english` | 1 for an English interface, 0 for German. Takes one language identifier; empty uses the first preferred language of macOS. |
| `bp_badge`, `bp_badge_pixels` | Main thread. Sets or previews BloodPad's own icon, 0 to 3. Applies while the app is running. |
| `bp_records`, `bp_add`, `bp_save`, `bp_load` | Builds, writes and reads the settings records, three UTF-8 fields each. |
| `bp_daily` | Main thread. Turns Sparkle's daily check on (1) or off (0), −1 only asks. Returns 1 if Sparkle does the daily check, plus 2 if it is on. |
| `bp_check`, `bp_checked`, `bp_decode`, `bp_release_page` | Update check through Sparkle or `BloodPadReleaseSource`, its result, response parsing and opening the update dialog or release page. |
| `bp_info`, `bp_colors`, `bp_seconds`, `bp_ticks`, `bp_measurement` | Version and system state, system colours, clocks and the search measurement. |
| `bp_release` | Release every snapshot, task and icon exactly once. NULL is allowed. |

### Known limits

- Only modern app bundles with an executable in `Contents/MacOS` are listed. Binary format, signature and architecture are not checked.
- Hidden files, package contents and unreadable subfolders may be missing from a scan.
- Not covered by the automated tests: real trackpad and mouse input, focus changes, actual app launches, multiple displays, Retina, VoiceOver, the global shortcut and installing an update.

## Support

Open an [issue](https://github.com/enrzh/BloodPad/issues) or write to [support@aiity.de](mailto:support@aiity.de).
