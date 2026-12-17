<h1 align="center">Every trip, a magazine you can step inside</h1>

<p align="center">Hundreds of photos from one trip. Do you really want to spend the evening sorting them?<br>
<strong>Journey automatically sorts your photos by trip on your Mac and turns each trip into a magazine.</strong><br>
Linger on a favorite shot to step into the scene and look around.</p>

<p align="center"><a href="https://github.com/baiyida68092-del/Journey/releases/latest"><b>Download for Mac</b></a>　·　<a href="#try">Try the sample trips</a>　·　<a href="README.md">简体中文</a><br>
<sub>Apple silicon · macOS 27 or later · Simplified Chinese interface · MIT</sub></p>

<p align="center"><img src="docs/images/journey-mac.jpg" width="1280" alt="Journey for Mac promotional artwork showing a mountain ridge dissolving into points at the edge of the display"></p>

## One trip, even when you change cities

A few days away can leave you with hundreds of photos and a handful of ticket screenshots. Connect Apple Photos and Journey uses the times, locations and stops along the way to work out which pictures belong together. It skips recognized screenshots and lays out the trip day by day. **You can start reading without making an album first.**

An afternoon at an exhibition or a walk across town can get its own issue too.

<p align="center"><img src="docs/images/covers.gif" width="800" alt="The pointer skims two covers. The type and pictures move independently and the location changes with each photo."></p>

**Skim a trip right on the cover.** Slide the pointer across it to see different stops pass beneath the lettering. The location changes with each picture. Open the issue to pick up on the day you last viewed.

Journey picks up to three shots, giving favorites extra weight and making room for different days and scenes. It looks for faces when placing the type. You can choose the cover photo, change the layout and write a title of your own.

## Step into an ordinary photo

Brush the pointer across a photo in a trip and a few particles follow it. **Hold still for 2.5 seconds and the picture opens into a 3D point cloud.**

<p align="center"><img src="docs/images/into-the-frame.gif" width="720" alt="As the viewpoint moves through a point cloud, the near cliff sweeps past while distant peaks barely move."></p>

Drag to shift your viewpoint. Watch the cliff slide past while the distant peaks barely move. Press Space to see the original, then press again to return to the same depth.

Journey reads depth data from the photo when available. For an ordinary shot, it estimates depth on your Mac. Export an **eight-second MP4** to send the scene to someone who was there.

## Find the day, even if you forgot the date

Press <kbd>⌘</kbd> <kbd>K</kbd> and type a place you remember. **One search lets you open a picture, the day you took it or the entire trip.** When a friend asks what else you did that day, the answer is right above the photo.

<p align="center"><img src="docs/images/kyoto-search.png" width="500" alt="A single search returns a trip, a day and individual pictures."></p>

Remember the neighborhood? Browse the map. Remember dinner or the people at the table? Try **美食** (Food) or **人物** (People). A group shot over dinner can appear in both.

<p align="center"><img src="docs/images/topics.gif" width="528" alt="The map lifts, the plate turns and two prints fan out as the pointer moves across the cards."></p>

**Halfway through picking the keepers?** Select **未挑片** to see what’s left. Use **寻找相似照片** to compare takes of the same scene, then mark picks and skips in batches. Your originals stay in Apple Photos.

## See what changed between visits

The second time you stand on the same corner, you may have forgotten what you photographed the first time.

**重逢** pairs photos taken near each other on separate trips in your library. Choose **叠看** and slide the divider. How much taller is that tree? Is the shop still there? Select either date to go back to that visit.

<a id="try"></a>

## Try Journey without granting photo access

[Download Journey 1.0.0](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)　·　[Release notes](https://github.com/baiyida68092-del/Journey/releases/tag/v1.0.0)　·　[SHA-256 checksum](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256)

Unzip the app and move it to Applications. This build is ad hoc signed and has not been notarized by Apple. macOS may block it. You can also build from source using the instructions below.

Choose **先看示例** on the welcome screen. Skim a cover, open it and rest the pointer on a photo. The samples need no photo permissions. Connect Apple Photos or import files when you’re ready.

Photo grouping, cover layout and depth estimation run on your Mac. Maps and iCloud originals may use the network. Imports and automatic archiving can store local copies. [Read the privacy notes](PRIVACY.md).

---

## How it works

Journey uses SwiftUI for the interface and PhotoKit to read the photos you authorize.

| Experience | Approach | Source |
| --- | --- | --- |
| Trip detection | Familiar places, time gaps and distance help connect days. Image fingerprints and brightness help identify near duplicates. | [Trip detection](MyApp/JourneyExperience.swift) · [Grouping](MyApp/JourneyLibrary.swift) |
| Live covers | Favorites, ratings and scene variety guide the selection. Faces and local brightness inform type placement. The type and photograph respond independently to the pointer. | [Selection](MyApp/JourneyEditions.swift) · [Layout](MyApp/JourneyCoverLayout.swift) · [Motion](MyApp/JourneyLiveCover.swift) |
| Spatial photos | Journey prefers embedded depth, falling back to Depth Anything V2 Small on Core ML. Metal draws the point cloud. A single view cannot recover hidden scenery. | [Depth](MyApp/JourneyDepth.swift) · [Rendering](MyApp/PassageRenderer.swift) · [Export](MyApp/PassageMovie.swift) |
| Search and return visits | Visual matching compares edges, colors and aspect ratios. Return visits must be at least 30 days apart and within 150 metres. Frequently visited areas are filtered to reduce routine matches. | [Search](MyApp/PhotoCatalog.swift) · [Similarity](MyApp/PhotoSimilarity.swift) · [Return visits](MyApp/JourneyReunion.swift) |

<a id="build"></a>

<details>
<summary>Build, test and verify locally</summary>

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

<details>
<summary>Demo credits</summary>

The hero is a promotional composite. The cover and album GIFs use SwiftUI views with a scripted pointer. The point cloud GIF comes from an in-app film export. [Still preview](docs/images/library.jpg) · [Original photograph](https://www.pexels.com/photo/27586826/)

</details>

[Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Feedback](https://github.com/baiyida68092-del/Journey/issues/new/choose) · [Privacy](PRIVACY.md) · [Security](SECURITY.md) · [MIT license](LICENSE) · [Third-party credits](THIRD_PARTY.md)
