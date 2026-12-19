<img src="docs/AppIcon.png" width="96" alt="">

# BetterMemory

Drop in a folder of photos and videos, choose a style and add music. BetterMemory groups up to four shots per slide and exports a Full HD or 4K MP4. Everything runs locally on your Mac.

**[Download BetterMemory 1.6](https://github.com/BoThomas/BetterMemory/releases/download/v1.6/BetterMemory-1.6-macOS-arm64.zip)** · Apple silicon · macOS 14+ · English and German

![Photo Stack with three prints on a midnight blue background and the timeline below](docs/editor.jpg)

## Install

Unzip `BetterMemory-1.6-macOS-arm64.zip` and drag BetterMemory to Applications.

### First launch

BetterMemory is self-signed (`now Developer`) and has no Apple notarization. If macOS blocks it, compare the ZIP’s SHA-256 checksum with the [release notes](https://github.com/BoThomas/BetterMemory/releases/tag/v1.6).

```sh
shasum -a 256 ~/Downloads/BetterMemory-1.6-macOS-arm64.zip
```

Only if the checksum matches and you trust the download, choose **System Settings → Privacy & Security → Open Anyway**. [Apple’s guide](https://support.apple.com/en-us/102445)

## Create a Memory

1. Drop files or a folder into the window. Slides start with the oldest photos and videos.
2. In **Memory**, try Classic, Gallery, Slide Night, Photo Stack or Panorama. Switching styles keeps your edits and playlist. In Photo Stack, choose one of eight backgrounds or use your own image.
3. In **Music**, open [**Explore Music**](docs/library.jpg) to preview ten built-in tracks. Click **+** to add a track, or drag in your own music. Trim tracks with the scissors and drag to reorder them.
4. Add a title and fade under **Start & End**. Press Space to preview, then **⌘E** to export.

<a href="docs/music.jpg"><img src="docs/music.jpg" width="49%" alt="Trimming music, setting crossfades and adjusting music during video audio"></a>
<a href="docs/title.jpg"><img src="docs/title.jpg" width="49%" alt="Setting the title, fade to black and music tail for Coastal Light"></a>

## Fine-tune the timeline

- In **Slide**, open the arrow beside **Change Layout** to compare crops. **Auto Layout** chooses the least cropping.
- Drop files onto slides or into gaps. Drag slides into gaps to move them or onto each other to swap. Hold **⌘** to move an item to a slide with room.
- **Regroup Slides** can rearrange the whole Memory, start at the current slide or leave it untouched and start at the next one.

Share the MP4. Project files reference the original files on your Mac.

[MIT license](LICENSE) · [Build script](build-app.sh) · [Tests](test.sh) · [Music credits](Resources/Music/catalog.json) ([CC0](https://creativecommons.org/publicdomain/zero/1.0/)) · [Lorem Picsum](https://picsum.photos/) photos ([Unsplash License](https://unsplash.com/license))

<!-- Picsum IDs in filmstrip order: 1018, 10, 11, 1044, 1035, 1015, 1039, 1050, 13, 16, 1043, 15, 1044, 1021, 29, 1036, 1045, 1022. -->
