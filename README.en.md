<p align="center"><img src="docs/images/journey-mac.jpg" width="1280" alt="Journey for Mac promotional art. A ridge in the Dolomites dissolves into points at the edge of a Mac display."></p>

<p align="center"><strong>Journey turns the photos on your Mac into travel magazines. Skim a trip right on the cover.</strong></p>

<p align="center"><a href="https://github.com/baiyida68092-del/Journey/releases/latest"><b>Download for Mac</b></a>　·　<a href="#try">Try the sample trips</a>　·　<a href="README.md">简体中文</a><br>
<sub>Apple silicon · macOS 27 or later · Simplified Chinese interface · MIT</sub></p>

<p align="center"><img src="docs/images/covers.gif" width="800" alt="The pointer crosses Shanghai and Kyoto. The lettering moves separately from the photographs as three days in Kyoto pass under one title."></p>

Watch the cover on the right. Move the pointer across it and you’ll pass the red gates of Fushimi Inari, the autumn leaves in Higashiyama and a pagoda at dusk in Gion. **Three days in Kyoto, without a click.**

Each cover has room for up to three pictures. Your favorites get a little extra weight. If you took a dozen shots of the same pagoda, Journey tries to save a spot for another day or a different scene. It also checks for faces when placing the type.

## Linger on the ridge

<p align="center"><img src="docs/images/into-the-frame.gif" alt="The near cliff sweeps past while the distant peaks barely move as a still photo opens into a 3D point cloud." width="720"></p>

Open a trip. Skim a photo and a few grains follow the pointer. Hold still for **2.5 seconds** and the picture bursts into a 3D point cloud.

Keep an eye on the cliff to the left as you drag. It slides past you while the peaks barely move. Press Space to see the original. Press again to return to the same depth.

Ordinary photos work too. Journey uses available depth data or estimates it on your Mac. The animation above came from Journey’s film exporter. You can send a friend the **eight-second MP4**. [See the original photograph](https://www.pexels.com/photo/27586826/)

## Was that tree here last time?

You know you have an old picture of this corner. Good luck remembering the year.

In your own library, Journey looks for photos from separate trips taken at least 30 days apart and within 150 metres of each other. A match can appear on the shelf under **重逢**. Choose **叠看** and slide the divider to see what changed. Click either date to revisit the rest of that day.

## The pagoda in Higashiyama

In the sample library, press <kbd>⌘</kbd> <kbd>K</kbd> and type `京都` (Kyoto). That brings 76 photos down to 11. Type `京都 东山` (Kyoto, Higashiyama) and you’re down to four.

<p align="center"><img src="docs/images/kyoto-search.png" width="572" alt="One search returns the Kyoto trip, the day in Higashiyama and four photographs."></p>

Click a thumbnail to open the picture. If a friend asks what else you did that day, click **东山** just above it.

<p align="center"><img src="docs/images/topics.gif" width="528" alt="The map lifts, the dessert plate turns and two prints fan out as the pointer passes over the three albums."></p>

Sometimes all you remember is the strawberry cake. Try **美食** (Food). The shot of your friend holding the plate can turn up in **人物** (People) too.

### Picking the keepers

Apple Photos keeps your originals. Journey skips recognized screenshots when grouping the library and favors the shot you starred among near duplicates.

- **Several takes of the same shot?** Choose **寻找相似照片** to look for similar compositions and colors.
- **Halfway through a batch?** Open **照片浏览** and select **未挑片** to pick up where you left off. Mark picks or skips in batches, then narrow your picks to four stars and up.
- **Saving a trip for later?** Bookmark the cover. When you reopen a trip, you can continue from the day you last viewed.

<a id="try"></a>

## Take a first look

[Download Journey 1.0.0](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)　·　[Release notes](https://github.com/baiyida68092-del/Journey/releases/tag/v1.0.0)　·　[SHA-256 checksum](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256)

Unzip the app and move it to Applications. This build is ad hoc signed and has not been notarized by Apple. If macOS blocks it, you can build from source using the steps below.

On the welcome screen, select **先看示例** to try the samples without granting photo access. Choose **体验入画** to explore spatial photos, or try the Kyoto search above. Import files or connect Apple Photos when you’re ready.

**Photo grouping, cover layout and depth estimation run on your Mac.** Maps and iCloud originals may use the network. [Read the privacy notes](PRIVACY.md).

<details>
<summary>For developers · Build, test and verify</summary>

The hero is an illustrated Mac mockup based on the sample landscape. The cover and album GIFs use Journey’s SwiftUI views with a scripted pointer path. [Still preview](docs/images/library.jpg) · [Photo selection](MyApp/JourneyEditions.swift) · [Cover motion](MyApp/JourneyLiveCover.swift) · [Matching return visits](MyApp/JourneyReunion.swift)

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
