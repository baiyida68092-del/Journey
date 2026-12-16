<p align="center"><img src="docs/images/journey-poster.jpg" alt="Journey 产品海报：山间照片与旅途典藏界面" width="1280"></p>

<p align="center"><b>走进一张照片，重新看见一趟旅途。</b><br>
Journey 是一款 Apple 芯片 Mac 上的照片档案与空间观看应用。</p>

<p align="center"><b>简体中文</b> · <a href="README.en.md">English</a> · <a href="https://github.com/baiyida68092-del/Journey/releases/latest">下载 macOS 版</a></p>

## 01 · 入画：一张照片，有了前后景

把光标停在旅途的一张照片上。颗粒从画面里散开，平面照片变成可以转动视角的三维点云。拖动绕看，点一下想靠近的地方；也可以切到「点云长廊」，沿着同一趟旅途继续看。想把这一幕带走，就导出一段 **8 秒 MP4**。

<p align="center"><img src="docs/images/into-the-frame.gif" alt="Journey 实际渲染：山脊照片从平面展开为可穿行的点云，再回到原图" width="640"></p>

<sub>这段动图由 Journey 的短片导出功能渲染，采用公开示例照片。<a href="https://www.pexels.com/photo/27586826/">照片来源</a> · <a href="docs/images/journey-poster.jpg">静态预览</a></sub>

## 02 · 旅途典藏：散步也值得有一本

周末散步、看展、远行，不必先建文件夹。导入照片或连接 Mac 的「照片」后，Journey 用拍摄时间和可用地点把照片串成旅途。不是每一张都有 GPS，也不是每一天都要去远方。首页像一排封面，打开一本才看到章节、相片和地图。

书名也可以换一种口吻。「换个名字」会依照片场景、日期和手记给出不同方向，把候选直接排在封面上。你选下来的名字优先；书签、题记和封面版式都能留下来。

<p align="center"><img src="docs/images/titles.png" alt="换个名字：同一趟散步的三张标题与封面预览" width="1040"></p>

## 03 · 重逢：换一条路找回照片

记得地点，就从地图进去；记得那一天，就从日历找。也可以循着人物、美食、收藏或「时光回顾」重新发现同一趟里的照片。**归档解决怎么收，重逢解决下次怎么找。**

## 技术一瞥

- **照片在本机整理。** SwiftUI 搭建原生界面，PhotoKit 接入获准访问的系统图库，时间与地点用于归类。场景分类、命名、估深在 Mac 上完成；地图和 iCloud 原件可能联网。见[隐私说明](PRIVACY.md)。
- **估深和渲染分开。** 有可用的照片深度数据就优先使用；普通照片由 Core ML 运行 Depth Anything V2 Small 估计相对深度，Metal 再把颜色与深度画成点云。单张照片没有拍到的区域不会被真实复原。
- **只为正在看的画面做计算。** 照片流按可见范围布置，深度逐步细化，也能直接点「入画」，不依赖悬停。源码入口：[图库排布](MyApp/JourneyInfiniteGallery.swift) · [深度处理](MyApp/JourneyDepth.swift) · [空间交互](MyApp/JourneyPassageView.swift)。

## 体验与构建

**Apple 芯片 Mac · macOS 27 或更新版本 · 简体中文界面**

1. [下载 Journey 1.0.0](https://github.com/baiyida68092-del/Journey/releases/tag/v1.0.0)。可同时下载 [SHA-256 校验文件](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256)。
2. 解压后将 Journey 拖入「应用程序」。现有安装包使用 ad hoc 签名，未经 Apple 公证，系统可能阻止打开；也可以自行从源码构建。
3. 第一次打开直接选「体验入画」。示例旅途无需授权你的照片图库。

<details>
<summary>源码构建、测试与验包</summary>

使用完整的 Xcode（已验证 Xcode 27.3 / macOS 27.3），从仓库根目录运行：

```sh
zsh Tools/build-mac.zsh test
zsh Tools/build-mac.zsh
```

最后一行会给出 `Journey.app` 路径。也可打开 `Journey.xcodeproj`，选择 `MyApp` 和 My Mac。没有 Metal Toolchain 时脚本会校验并使用随附着色器库；修改着色器后需安装工具链。运行 `zsh Tools/package-mac.zsh` 可生成安装包和校验文件。核对公开下载包：

```sh
shasum -a 256 -c Journey-1.0.0-macOS-arm64.zip.sha256
```

</details>

[更新记录](CHANGELOG.md) · [参与开发](CONTRIBUTING.md) · [隐私](PRIVACY.md) · [安全反馈](SECURITY.md) · [MIT 许可](LICENSE) · [第三方素材与依赖](THIRD_PARTY.md)
