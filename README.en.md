<p align="center"><img src="docs/images/journey-poster.jpg" alt="Journey poster with a mountain photograph and the app’s journey library" width="1280"></p>

<p align="center"><b>Step inside a photograph. Find the journey around it.</b><br>
Journey is a photo archive and spatial viewer for Apple silicon Macs.</p>

<p align="center"><a href="README.md">简体中文</a> · <b>English</b> · <a href="https://github.com/baiyida68092-del/Journey/releases/latest">Download for macOS</a></p>

## 01 · Into the Frame

Rest the pointer on a photo. A trail of particles wakes up around it, and the flat image opens into a 3D point cloud. Drag to orbit, click a point to move closer, or walk through photos from the same trip in the point-cloud corridor. You can take a piece of it with you as an **eight-second MP4**.

<p align="center"><img src="docs/images/into-the-frame.gif" alt="Rendered by Journey: a mountain photo opens into a navigable point cloud, then returns to the original frame" width="640"></p>

<sub>Rendered with Journey’s film exporter using a public sample photo. <a href="https://www.pexels.com/photo/27586826/">Photo credit</a> · <a href="docs/images/journey-poster.jpg">Still preview</a></sub>

## 02 · A walk deserves its own book

A Saturday walk, an afternoon at an exhibition, a trip away. They all belong on the same shelf. Import files or connect the Mac Photos library, and Journey groups shots by capture time and available locations. The library shows covers first; open a journey to see its chapters, photos and map.

If an automatic title doesn’t sound right, try **Rename**. Journey draws on the scenes, dates and notes to suggest different titles and lays each one out on the cover. Your choice takes precedence. Leave a bookmark or an inscription, or choose a new cover layout.

<p align="center"><img src="docs/images/titles.png" alt="The same walk shown with three different cover titles and layouts" width="1040"></p>

## 03 · Find it again, a different way

Remember a street corner? Start from the map. Remember the date? Use the calendar. People, food, favorites and the replay view offer other ways back into the same photos.

## Under the hood

- **Organized on your Mac.** The native interface uses SwiftUI; PhotoKit reads the Photos library only after permission. Grouping, scene analysis, title suggestions and depth estimation run locally. Maps and original files from iCloud may use the network. See the [privacy notes](PRIVACY.md).
- **Depth and rendering are separate.** Journey uses embedded depth when available, otherwise Core ML estimates relative depth with Depth Anything V2 Small. Metal draws the colored points. A single photo cannot recover parts of a scene the camera never saw.
- **Work stays close to the viewport.** The photo stream lays out the visible region, depth improves in stages, and a direct **Into the Frame** action is available without hovering. Code: [gallery](MyApp/JourneyInfiniteGallery.swift) · [depth](MyApp/JourneyDepth.swift) · [spatial viewer](MyApp/JourneyPassageView.swift).

## Try it or build it

**Apple silicon · macOS 27 or later · The app UI is in Simplified Chinese**

1. [Download Journey 1.0.0](https://github.com/baiyida68092-del/Journey/releases/tag/v1.0.0), optionally with its [SHA-256 checksum](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256).
2. Unzip and move Journey to Applications. The current macOS package is ad hoc signed and not notarized. If macOS blocks it, you can build it from source instead.
3. On first launch, choose **体验入画** to try the spatial viewer with sample journeys. You do not need to give Journey access to your own library.

<details>
<summary>Build, test and verify a download</summary>

Use full Xcode (tested with Xcode 27.3 on macOS 27.3). From the repository root:

```sh
zsh Tools/build-mac.zsh test
zsh Tools/build-mac.zsh
```

The script ends by printing the path to `Journey.app`. Or open `Journey.xcodeproj` and select the `MyApp` scheme and My Mac. The script verifies and uses the bundled Metal library if the toolchain is absent; shader changes require the Metal toolchain. Run `zsh Tools/package-mac.zsh` to produce the archive and checksum. To check the public download:

```sh
shasum -a 256 -c Journey-1.0.0-macOS-arm64.zip.sha256
```

</details>

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [MIT license](LICENSE) · [Third-party credits](THIRD_PARTY.md)
