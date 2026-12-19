<img src="docs/AppIcon.png" width="96" alt="">

# BetterMemory

[Download BetterMemory](https://github.com/BoThomas/BetterMemory/releases) · [MIT license](LICENSE)

Turn a folder of photos and video clips into a movie with your own music. BetterMemory groups portrait and landscape shots, chooses layouts for up to four items per slide, and adds gentle motion and dissolves. You can export the first cut immediately or adjust individual slides.

**Native macOS · Apple silicon · macOS 14 or later · English and German**

## Install

1. Download `BetterMemory-1.4-macOS-arm64.zip` from [Releases](https://github.com/BoThomas/BetterMemory/releases). The source archives do not include the built app.
2. Extract the ZIP and move BetterMemory to Applications.
3. Choose a folder or drop photos, videos and music into the window.

### First launch

The download is signed with the project's own certificate (`now Developer`) and has no Apple notarization. If macOS blocks the first launch, verify that the ZIP came from this project's release page and compare its checksum with the release notes.

```sh
shasum -a 256 ~/Downloads/BetterMemory-1.4-macOS-arm64.zip
```

If you trust the download and the checksum matches, try opening BetterMemory, then go to **System Settings → Privacy & Security → Open Anyway** and confirm. See [Apple’s instructions](https://support.apple.com/en-us/102445). If the checksum differs, discard the download. You can also [build from source](#build-and-test).

### Language

BetterMemory follows your Mac’s language preferences. To [choose a language just for this app](https://support.apple.com/guide/mac-help/change-the-system-language-mh26684/mac), use **System Settings → General → Language & Region → Applications**, then reopen BetterMemory. Automatically generated month captions follow the app language in previews and exports. Your own title stays as written.

## Make a movie

1. **Movie** starts with the oldest capture. Choose another sort order, set the number of items per slide and adjust the zoom, spacing and timing. Enable month changes to show the month and year at the top right.
2. **Slide** lets you change a layout or set a video’s start time and length. Auto Layout chooses the arrangement with the least cropping.
3. **Music** lets you reorder and trim tracks. The playlist loops with adjustable crossfades. Video audio fades in and out, with optional volume normalization and adjustable music ducking.
4. **Start & End** adds a multiline title over a dark background or your first photo. Set the fade to black and how long music continues afterward. A final photo slide extends if necessary. A video keeps its chosen cut.
5. **Export Movie** writes a Full HD or 4K MP4 with H.264 video at 30 fps and AAC audio when present.

Preview and export use standard dynamic range (SDR). BetterMemory maps HDR video highlights before combining clips with photos. The exported MP4 uses Rec. 709.

Media support depends on the codecs available on your Mac. Common inputs include JPEG, HEIC, PNG, MOV, MP4, WAV, MP3 and M4A. Use local, unprotected files.

## Edit the first cut

| Action | How |
| --- | --- |
| Swap two photos or clips | Drag an item in the paused preview or slide list onto another item, including one in a filmstrip thumbnail. |
| Move to another slide | Hold Control when dropping on a slide with room. Empty slides disappear. |
| Create a slide | Drag an item onto the plus between thumbnails. |
| Swap slides | Drag one thumbnail onto another. The title stays first. |
| Play or pause | Space |
| Previous or next slide | ← or → |
| Undo or redo | ⌘Z or ⇧⌘Z |
| Open, save or export | ⌘O, ⌘S or ⌘E |

Changing the sort order or grouping limits rebuilds the slides. Undo restores the previous arrangement. Manual moves switch the movie to manual order.

## Projects and privacy

BetterMemory processes media locally using SwiftUI, Image I/O, Core Image and AVFoundation. It has no account, upload service or telemetry. Removing an item from a movie leaves the source file untouched.

A `.bettermemory` file contains editing choices, dates and absolute paths to the originals. Keep those files in place. To share the movie, share the exported MP4. Project files can reveal personal information, including your local username.

The latest automatic draft lives in `~/Library/Application Support/BetterMemory/Entwurf.bettermemory`. Use **File → Load Last Draft** to recover it. Save separate projects with ⌘S.

## Build and test

On an Apple silicon Mac with current Xcode Command Line Tools, run

```sh
./build-app.sh
open outputs/BetterMemory.app
```

Local builds use an ad hoc signature if the release identity is unavailable. The release build uses `./build-app.sh --require-identity` to require and verify the configured signing certificate.

The build also creates `outputs/BetterMemory.zip`. The app has no third-party runtime dependencies.

Run `./test.sh` in a logged-in graphical session with FFmpeg (including libx265) and Python 3 installed. The suite generates synthetic media, exercises a 1,000-item import, tests editing in both languages and checks rendered frames and audio in MP4 exports. Test files stay in `.build/`.

## License

BetterMemory is available under the [MIT license](LICENSE).
