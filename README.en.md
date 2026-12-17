<h1 align="center">Journey · A travel magazine you can step inside</h1>

<p align="center">Home with hundreds of pictures and no time to sort them?<br>
<strong>Journey turns the photos on your Mac into a magazine for each trip.</strong><br>
Skim the cover, open a day and linger on a favorite shot to explore it in 3D.</p>

<p align="center"><a href="#download"><strong>Download for Mac</strong></a>　·　<a href="README.md">简体中文</a></p>

<p align="center"><img src="docs/images/journey-mac.jpg" width="1120" alt="Journey for Mac with a mountain ridge dissolving into points at the edge of the display"></p>

## 📖 One trip, one issue

Connect Apple Photos and Journey uses capture times and stops along the way to group pictures across days and cities. A walk across town or an afternoon at an exhibition can get its own issue too.

<p align="center"><img src="docs/images/covers.gif" width="760" alt="The pointer skims two covers. The lettering moves independently as the photos and locations change."></p>

Move across the cover to preview up to three pictures. Journey gives favorites extra weight and tries to include different days and scenes. Choose your own cover shot, change the layout or write a title of your own.

<br>

## ✨ Step into an ordinary photo

Open a trip and move the pointer across a picture. A few particles follow it. **Hold still for 2.5 seconds** and the image opens into a 3D point cloud. Drag to shift your viewpoint. The cliff slides past while the distant peaks barely move.

<p align="center"><img src="docs/images/into-the-frame.gif" width="680" alt="The foreground and distant peaks move at different speeds before the view returns to the original photo"></p>

Journey estimates depth on your Mac when the photo has no depth data. Press Space to check the original, or export an **eight-second MP4** to send to a friend.

<br>

## 🗺️ Find a trip through a place, a meal or a face

<p align="center"><img src="docs/images/topics.gif" width="528" alt="The map lifts, the plate turns and two prints fan out as the pointer passes"></p>

[Apple Photos](https://support.apple.com/guide/photos/find-and-name-people-and-pets-phtad9d981ab/mac) lets you look up people by name. Journey’s People album gathers shots of people across trips without asking who anyone is. **A photo of a friend holding a birthday cake can appear in both Food and People.**

- **Remember the place?** Select a stop on the photo map, browse the pictures taken there and open the trip to revisit that day.
- **Remember dinner?** Look in Food (美食) or People (人物). Right-click a photo that belongs to a trip and choose **查看所属旅程** to see where you went before and after the meal.

<br>

## 🌓 One place, two visits

Journey looks for photos from separate trips taken at least 30 days apart and within 150 metres of each other. Open **重逢**, choose **叠看** and drag the divider to compare the two visits. Select either date to reopen that day.

<p align="center"><img src="docs/images/reunion.gif" width="480" alt="A moving divider reveals the same street in daylight and after dark"><br>
<sub>Sample photos and illustrative dates</sub></p>

<br>

## 🔎 Find the day without the date

Press <kbd>⌘</kbd> <kbd>K</kbd> and enter a place you remember. One search lets you open a single picture, the day you took it or the entire trip.

<p align="center"><img src="docs/images/kyoto-search.png" width="440" alt="A place search returns one trip, one day and individual photos"></p>

---

<a id="try"></a>
<a id="download"></a>

## 📥 Download and install

**[Download Journey 1.0.0 for Mac (ZIP)](https://github.com/yida007Pro/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)**　·　[GitHub Releases](https://github.com/yida007Pro/Journey/releases/latest)

Apple silicon · macOS 27 or later · Simplified Chinese interface

Unzip Journey and drag it to Applications. Choose **先看示例** on the welcome screen to try the sample trips without granting photo access. This release is ad hoc signed and has not been notarized by Apple. macOS may block it.

Photo grouping and depth estimation run locally. Imports and automatic archiving can save local copies. Maps and iCloud originals may use the network. [Privacy notes](PRIVACY.md)

<a id="build"></a>

## 🛠️ Development

SwiftUI · PhotoKit · Vision · Core ML · Metal

<details>
<summary>How it works and where to find the code</summary>

- [Trip detection](MyApp/JourneyExperience.swift) uses familiar places, time gaps and travel distances. Image fingerprints help reduce near duplicates.
- [Cover selection](MyApp/JourneyEditions.swift) weighs favorites, ratings and scene variety. [Layout](MyApp/JourneyCoverLayout.swift) accounts for faces and local brightness. [Type and photos](MyApp/JourneyLiveCover.swift) respond independently to pointer movement.
- [Depth processing](MyApp/JourneyDepth.swift) prefers embedded depth and falls back to Depth Anything V2 Small on Core ML. [Metal](MyApp/PassageRenderer.swift) draws the point cloud. A single photo cannot recover hidden scenery.
- [Albums](MyApp/JourneyAlbumIndex.swift) use Vision to detect food and people independently without recording anyone’s identity. [Return visits](MyApp/JourneyReunion.swift) use nearby locations across trips and filter frequently visited areas to reduce routine matches.

</details>

<details>
<summary>Build and test locally</summary>

Install full Xcode and run these commands from the repository root. Tested on macOS 27.3 with Xcode 27.3.

```sh
zsh Tools/build-mac.zsh test
zsh Tools/build-mac.zsh
```

The script prints the app path. It verifies and uses the bundled shader library if the Metal Toolchain is missing. Install the toolchain to rebuild modified shaders.

</details>

[Contributing](CONTRIBUTING.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY.md)
