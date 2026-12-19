<img src="docs/AppIcon.png" width="96" alt="">

# BetterMemory

Turn a folder of photos and videos into a movie with your own music. BetterMemory arranges up to four shots per slide and adds gentle motion and dissolves. Everything runs locally on your Mac.

**[Download BetterMemory](https://github.com/BoThomas/BetterMemory/releases)** · Apple silicon · macOS 14+ · English and German

![BetterMemory arranging three photos of waterfalls and a fjord on a single slide](docs/editor.jpg)

## Install

Unzip `BetterMemory-1.4-macOS-arm64.zip` and drag the app to Applications.

### First launch

BetterMemory is self-signed (`now Developer`) and has no Apple notarization. If macOS blocks it, compare the ZIP’s SHA-256 checksum with the release notes.

```sh
shasum -a 256 ~/Downloads/BetterMemory-1.4-macOS-arm64.zip
```

Only if the checksum matches and you trust the download, choose **System Settings → Privacy & Security → Open Anyway**. [Apple’s guide](https://support.apple.com/en-us/102445)

## Make a movie

1. Drop a folder into BetterMemory. Slides start with the oldest photos and videos.
2. Drag in your music. Press Space to preview, or add a title and fade under **Start & End**.
3. Choose **Export Movie** (⌘E) for a Full HD or 4K MP4.

Share the MP4. Project files contain local paths to your originals.

<a href="docs/title.jpg"><img src="docs/title.jpg" width="49%" alt="Editing the Northern Trails title slide and fade to black"></a>
<a href="docs/music.jpg"><img src="docs/music.jpg" width="49%" alt="Adjusting playlist crossfades and video audio with a preview of the northern lights"></a>

Photos via [Lorem Picsum](https://picsum.photos/) under the [Unsplash License](https://unsplash.com/license).

<!-- Picsum IDs in filmstrip order: 1018, 10, 11, 1044, 1035, 1015, 1039, 1050, 13, 16, 1043, 15, 1044, 1021, 29, 1036, 1045, 1022. -->

[MIT license](LICENSE) · [Build script](build-app.sh) · [Tests](test.sh)
