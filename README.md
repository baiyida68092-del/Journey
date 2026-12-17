<p align="center"><img src="docs/images/journey-poster.jpg" alt="Journey for Mac，山脊照片与旅途典藏书架" width="1280"></p>

<h1 align="center">把一次出门，变成一本能走进去的旅途杂志。</h1>

<p align="center">Journey 会把 Mac 上散落的照片按行程编成册。翻到喜欢的那一页，停一停，走进照片里。</p>

<p align="center"><a href="https://github.com/baiyida68092-del/Journey/releases/latest"><b>下载 Mac 版</b></a>　·　<a href="#try">试试示例旅程</a>　·　<a href="README.en.md">English</a><br>
<sub>Apple 芯片 · macOS 27 及以上 · 简体中文 · MIT 开源</sub></p>

## 01　入画，把光标停在山脊上

看这张多洛米蒂的照片。先盯住左边的岩壁，再看远处的山峰。视角一动，近处的岩石从眼前掠过，远山却只挪了一点。

<p align="center"><img src="docs/images/into-the-frame.gif" alt="多洛米蒂的岩壁、草坡与远山在三维点云中逐层分开，随后回到原照" width="720"></p>

<p align="center"><sub>由 Journey 的 8 秒短片导出功能实际渲染　·　<a href="https://www.pexels.com/photo/27586826/">示例原照</a>　·　<a href="docs/images/journey-poster.jpg">静态预览</a></sub></p>

在照片流里，光标扫过只会扬起几粒光点。**停留片刻，照片就会展开成三维点云。** 拖动换个角度，点一下山路，向那里靠近。切到「点云长廊」，还能接着看这一趟的其他照片。

普通照片也能试。Journey 在 Mac 上估算远近，原片带有可用深度时会优先采用。画面之外的景物仍留给想象。

## 02　旅途杂志，一次散步也能独立成刊

在京都拍了三天，回家想给朋友看，第一张从哪儿讲起？

打开《京都秋日》，封面是东山的红叶。往里翻，第一天的塔、第二天的鸟居、第三天的祇园，沿着你走过的顺序排开。回到书架，旁边还放着上周六的展览和家附近的一次散步。

![旅途典藏首页，梧桐树下的散步、周六去看展和京都秋日各有自己的封面](docs/images/library.jpg)

**给这一期取个只有你会取的名字。** 手记写着「路过街角的老房子，又沿着梧桐树多走了一站」。右键封面，选「换个名字」，看看同一张照片印上三个标题的样子。

![散步的三个封面候选，多走了一站、街角的梧桐、下一站以前](docs/images/titles.png)

「街角的梧桐」记下了地点。「多走了一站」记下了那天为什么舍不得回去。保存后，自动整理会保留你的选择。还可以换版式、写题记，或为想再翻的一册加上书签。

## 03　只记得东山那座塔，也能找回那一天

继续用 Mac 的「照片」保管原片。Journey 在上面多做了一层整理，让你从**一趟行程、一次停留、一张照片**三个范围里直接选。

**76 张 → 11 张 → 4 张**　这是内置示例里可以亲手试的搜索。

按下 <kbd>⌘</kbd> <kbd>K</kbd>，输入 `京都`，找到这趟的 11 张。再加一个词，输入 `京都 东山`，只剩当天的 4 张。想把塔发给朋友，直接点缩略图。想看看那天还去了哪儿，点「东山」。想从头讲，点《京都秋日》。

<p align="center"><img src="docs/images/kyoto-search.png" width="572" alt="示例实测，搜索京都 东山，同屏显示京都秋日、东山拍摄日和四张照片"></p>

### 少翻几屏，少挑一遍

| 当你遇到这种情况 | Journey 帮你省下的步骤 |
| --- | --- |
| 旅行照片里混着订票截图和一串连拍 | 整理系统图库时跳过已识别的截屏，近乎相同的画面优先保留收藏。原图库照常保留。 |
| 只记得一张相似的构图 | 打开照片，选择「寻找相似照片」，从画面本身开始找。 |
| 昨晚挑到一半，今天还要继续 | 在「照片浏览」选「未挑片」，批量标记「入选」或「略过」。定稿时只看「入选」里四星及以上的照片。 |
| 忘了餐厅叫什么，只记得那块蛋糕 | 从「美食」翻起。想找同行的人，也可以打开「人物」专辑。 |

<a id="try"></a>

## 第一次打开，先看示例

[下载 Journey 1.0.0](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)　·　[版本说明](https://github.com/baiyida68092-del/Journey/releases/tag/v1.0.0)　·　[SHA-256 校验文件](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256)

解压后将 Journey 拖入「应用程序」。当前安装包使用 ad hoc 签名，未经 Apple 公证，macOS 可能阻止打开。也可以按下方步骤自行构建。

欢迎页选「先看示例」，无需开放私人图库。可以先点「体验入画」，也可以直接试试上面的搜索。准备好后，再导入文件或连接系统「照片」。

**照片整理、命名和深度估计都在 Mac 上完成。** 获取 iCloud 原件和地图时可能联网。[查看隐私说明](PRIVACY.md)

<details>
<summary>开发者入口 · 构建、测试与校验</summary>

SwiftUI 和 PhotoKit 负责图库体验，Core ML 运行 Depth Anything V2 Small，Metal 绘制点云。可从[旅途提取](MyApp/JourneyExperience.swift)、[组合筛选](MyApp/PhotoCatalog.swift)、[深度处理](MyApp/JourneyDepth.swift)和[空间交互](MyApp/JourneyPassageView.swift)读起。

使用完整的 Xcode，在仓库根目录运行以下命令。已在 Xcode 27.3 和 macOS 27.3 上验证。

```sh
zsh Tools/build-mac.zsh test
zsh Tools/build-mac.zsh
```

最后一行会给出 `Journey.app` 路径。也可打开 `Journey.xcodeproj`，选择 `MyApp` 和 My Mac。缺少 Metal Toolchain 时脚本会校验并使用随附着色器库。修改着色器后需安装工具链。运行 `zsh Tools/package-mac.zsh` 可生成安装包和校验文件。

将下载包和校验文件放入同一目录并运行

```sh
shasum -a 256 -c Journey-1.0.0-macOS-arm64.zip.sha256
```

</details>

[更新记录](CHANGELOG.md) · [参与开发](CONTRIBUTING.md) · [反馈问题](https://github.com/baiyida68092-del/Journey/issues/new/choose) · [安全反馈](SECURITY.md) · [MIT 许可](LICENSE) · [第三方素材与依赖](THIRD_PARTY.md)
