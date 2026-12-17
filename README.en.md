<p align="center"><img src="docs/images/journey-poster.jpg" alt="Journey for Mac, with a mountain ridge and a shelf of photo covers" width="1280"></p>

<h1 align="center">A travel magazine you can step inside.</h1>

<p align="center">Journey gathers the photos on your Mac into issues, one outing at a time. Linger on a frame to step into the scene.</p>

<p align="center"><a href="https://github.com/baiyida68092-del/Journey/releases/latest"><b>Download for Mac</b></a>　·　<a href="#try">Try the sample trips</a>　·　<a href="README.md">简体中文</a><br>
<sub>Apple silicon · macOS 27 or later · Simplified Chinese interface · MIT</sub></p>

## 01　Pause on the ridge

Look at the cliff on the left, then at the peaks behind it. As the viewpoint shifts, the cliff sweeps past while the distant mountains barely move.

<p align="center"><img src="docs/images/into-the-frame.gif" alt="A photograph of the Dolomites opens into a 3D point cloud and returns to the original frame" width="720"></p>

<p align="center"><sub>Rendered with Journey’s eight-second film exporter　·　<a href="https://www.pexels.com/photo/27586826/">Original photograph</a>　·　<a href="docs/images/journey-poster.jpg">Still preview</a></sub></p>

Brush the pointer across a photo and a few particles drift away. **Hold still and the picture opens into a 3D point cloud.** Drag to orbit, click the trail to move closer, or explore the rest of the trip in the point-cloud gallery.

An ordinary photo works, too. Journey estimates depth on your Mac when the file has no usable depth data. The effect can suggest distance, but it cannot recover scenery hidden from the camera.

## 02　An issue for every outing

Three days in Kyoto. A friend asks to see the trip. Where do you start?

Open the cover with the red leaves of Higashiyama. Inside, follow the pagoda on day one, the gates of Fushimi Inari on day two, and the streets of Gion on day three. Back on the shelf, Kyoto sits beside a Saturday exhibition and a walk around the neighborhood.

![Each trip gets its own cover in Journey’s library](docs/images/library.jpg)

**Give the issue a title you’d actually use.** In the sample walk, a journal entry mentions passing an old house and walking one more stop under the plane trees. Right-click the cover and choose **换个名字** to see three titles on the actual photograph.

![Three possible covers for a walk, from One More Stop to Before the Next Stop](docs/images/titles.png)

“The Plane Trees on the Corner” tells you where you were. “One More Stop” tells you how much you wanted to stay. Your choice sticks. Change the layout, write an inscription, or bookmark an issue to come back to.

## 03　Find that pagoda, even if you forgot the date

Keep your originals in Apple Photos. Journey lets you pick the scale of a memory from a single search result. Open the whole trip, jump to one day, or pick out a single frame.

**76 photos → 11 → 4.** Try it in the built-in library.

Press <kbd>⌘</kbd> <kbd>K</kbd> and search for `京都` to find the 11 Kyoto photos. Add a place with `京都 东山` to narrow it down to four. Pick a thumbnail to see the pagoda, **东山** to revisit that day, or **京都秋日** for all three days.

<p align="center"><img src="docs/images/kyoto-search.png" width="572" alt="One query shows the Kyoto trip, a day in Higashiyama and four matching photographs"></p>

### Spend less time sorting

| You remember… | Start here |
| --- | --- |
| A trip mixed with ticket screenshots and bursts | When grouping photos from the system library, Journey skips identified screenshots and favors your favorites among near-identical shots. Your originals stay in Photos. |
| A similar composition | Open the photo and choose **寻找相似照片** to use the picture itself as your query. |
| Stopping halfway through a selection | In **照片浏览**, filter to **未挑片** to resume. Mark picks or skips in batches, then narrow your picks to four stars and up. |
| The cake, but not the café | Open **美食** for food, or **人物** to look through photos of people. |

<a id="try"></a>

## Take a first look

[Download Journey 1.0.0](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)　·　[Release notes](https://github.com/baiyida68092-del/Journey/releases/tag/v1.0.0)　·　[SHA-256 checksum](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256)

Unzip the app and move it to Applications. This build is ad hoc signed and has not been notarized by Apple. If macOS blocks it, you can build from source using the steps below.

On the welcome screen, select **先看示例** to try the samples without granting photo access. Choose **体验入画** to explore spatial photos, or try the Kyoto search above. Import files or connect Apple Photos when you’re ready.

**Photo grouping, title suggestions and depth estimation run on your Mac.** Maps and iCloud originals may use the network. [Read the privacy notes](PRIVACY.md).

<details>
<summary>For developers · Build, test and verify</summary>

Built with SwiftUI and PhotoKit. Core ML runs Depth Anything V2 Small and Metal renders the point cloud. Explore [trip grouping](MyApp/JourneyExperience.swift), [filtering](MyApp/PhotoCatalog.swift), [depth processing](MyApp/JourneyDepth.swift) and [spatial interaction](MyApp/JourneyPassageView.swift).

Run these commands at the repository root with full Xcode. Tested with Xcode 27.3 on macOS 27.3.

```sh
zsh Tools/build-mac.zsh test
zsh Tools/build-mac.zsh
```

The script prints the path to `Journey.app`. Alternatively, open `Journey.xcodeproj` and select the `MyApp` scheme and My Mac. The script verifies and uses the bundled Metal library when the toolchain is missing. Shader changes require the Metal toolchain. Run `zsh Tools/package-mac.zsh` to create the archive and checksum.

To verify a download, run this command in the folder with the archive and checksum file.

```sh
shasum -a 256 -c Journey-1.0.0-macOS-arm64.zip.sha256
```

</details>

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Feedback](https://github.com/baiyida68092-del/Journey/issues/new/choose) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [MIT license](LICENSE) · [Third-party credits](THIRD_PARTY.md)
