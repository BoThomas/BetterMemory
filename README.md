<img src="docs/AppIcon.png" width="96" alt="">

# BetterMemory

Turn a folder of photos and videos into a Memory with your own music. BetterMemory arranges up to four shots per slide and adds gentle motion and dissolves. Everything runs locally on your Mac.

**[Download BetterMemory](https://github.com/BoThomas/BetterMemory/releases/latest)** · Apple silicon · macOS 14+ · English and German

![Five layout previews for a slide with two waterfalls and a fjord](docs/editor.jpg)

## Install

Unzip `BetterMemory-1.5-macOS-arm64.zip` and drag the app to Applications.

### First launch

BetterMemory is self-signed (`now Developer`) and has no Apple notarization. If macOS blocks it, compare the ZIP’s SHA-256 checksum with the release notes.

```sh
shasum -a 256 ~/Downloads/BetterMemory-1.5-macOS-arm64.zip
```

Only if the checksum matches and you trust the download, choose **System Settings → Privacy & Security → Open Anyway**. [Apple’s guide](https://support.apple.com/en-us/102445)

## Create a Memory

1. Drop a folder into BetterMemory. Slides start with the oldest photos and videos.
2. Drag in your music. Press Space to preview, or add a title and fade under **Start & End**.
3. Choose **Export Memory** (⌘E) for a Full HD or 4K MP4.

## Fine-tune a slide

- **Layout** — In the **Slide** tab, open the arrow next to **Change Layout** to compare crops using your own photos and video frames. **Auto Layout** picks the option with the least cropping.
- **Timeline** — Drop files on a slide to add them or in a gap to create a slide. Drag slides into gaps to move them or onto each other to swap. Hold ⌘ to move an item to a slide with room.
- **Regroup Slides** — Rearrange everything, start with the current slide, or change only the slides that follow it.

Share the MP4. Project files contain local paths to your originals.

<a href="docs/title.jpg"><img src="docs/title.jpg" width="49%" alt="Editing the Northern Trails title slide and fade to black"></a>
<a href="docs/music.jpg"><img src="docs/music.jpg" width="49%" alt="Adjusting playlist crossfades and video audio with a preview of the coastline"></a>

Photos via [Lorem Picsum](https://picsum.photos/) under the [Unsplash License](https://unsplash.com/license).

<!-- Picsum IDs in filmstrip order: 1018, 10, 11, 1044, 1035, 1015, 1039, 1050, 13, 16, 1043, 15, 1044, 1021, 29, 1036, 1045, 1022. -->

[MIT license](LICENSE) · [Build script](build-app.sh) · [Tests](test.sh)
