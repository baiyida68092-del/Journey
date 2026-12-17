<h1 align="center">一趟旅行，一本能走进去的杂志</h1>

<p align="center">拍了几百张照片，想重温一趟旅行，还得从头翻相册？<br>
<strong>Journey 在 Mac 上自动整理照片，每趟旅行独立成册。</strong><br>
把光标停在喜欢的照片上，就能走进三维画面，换个角度看当时的风景。</p>

<p align="center"><a href="https://github.com/baiyida68092-del/Journey/releases/latest"><b>下载 Mac 版</b></a>　·　<a href="#try">先用示例体验</a>　·　<a href="README.en.md">English</a><br>
<sub>Apple 芯片 · macOS 27 及以上 · 简体中文 · MIT 开源</sub></p>

<p align="center"><img src="docs/images/journey-mac.jpg" width="1280" alt="Journey for Mac 宣传图，屏幕里的山脊在边缘散成光点"></p>

## 从出发到回家，自动收进同一册

一次旅行跨了好几天，途中换过城市，照片里还夹着车票截图。连接系统「照片」后，Journey 会根据拍摄时间和沿途的停留地点，把同一趟旅行的照片按天排好，跳过识别出的截屏。**不用先建相册，也不用一张张往里加。**

周末看场展、沿街走一下午，也有机会单独成册。

<p align="center"><img src="docs/images/covers.gif" width="800" alt="光标划过两本旅途杂志，文字和底图错开移动，照片和下方的拍摄地点一起切换"></p>

**还没点开，就能先翻几页。** 光标划过封面，沿途的照片在标题下切换，拍摄地点也跟着变。点开一册，从上次读到的那天接着看。

Journey 会优先考虑你收藏的照片，为封面选出最多三张，尽量兼顾不同的日子和场景。排版时，标题会尽量避开人脸。你也可以自己定封面、换版式，用自己的话给这一趟起个名字。

## 一张普通照片，也能走进去

在旅途的照片流里，光标轻轻扫过，会带起几粒光点。**停留 2.5 秒，照片就会展开成三维点云。**

<p align="center"><img src="docs/images/into-the-frame.gif" width="720" alt="照片展开成点云，随着视角移动，近处的岩壁掠过，远山几乎不动"></p>

拖动视角，近处的岩壁从眼前掠过，远处的山尖几乎没动。按空格看一眼原片，再按一下，回到刚才的深度。

Journey 会读取照片自带的深度信息，普通照片则由 Mac 在本机估算远近。想把这一幕发给同行的人，可以直接导出 **8 秒的 MP4 短片**。

## 忘了日期，也能找回那一天

按 <kbd>⌘</kbd> <kbd>K</kbd>，输入还记得的地名。**一次搜索，能打开一张照片、拍摄当天，或整趟旅程。** 朋友问起合照那天还去了哪儿，点一下日期就能接着翻。

<p align="center"><img src="docs/images/kyoto-search.png" width="500" alt="同一组搜索结果按旅途、拍摄日和单张照片展示"></p>

只记得去过的街区，可以从地图上找。要是记得那顿饭，或者一起吃饭的人，就从「美食」或「人物」翻起。同一张聚餐照可以同时出现在两本专辑里。

<p align="center"><img src="docs/images/topics.gif" width="528" alt="光标依次滑过照片地图、美食和人物，折叠地图抬起，餐盘转动，相纸展开"></p>

**挑片挑到一半？** 下次选「未挑片」就能继续。遇到同一画面拍了好几遍，用「寻找相似照片」对照，再批量标记入选或略过。原片仍留在系统「照片」里。

## 再去一次，看看哪里变了

第二次站在同一个街角，你可能已经忘了第一次拍过什么。

「重逢」会在你的图库里找出不同旅途中在附近拍下的两张照片。打开「叠看」，左右拖动分界线，看看树长高了多少，街边那家店还在不在。点任一日期，就能回到那次旅行。

<a id="try"></a>

## 先试一趟，无需开放私人图库

[下载 Journey 1.0.0](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)　·　[版本说明](https://github.com/baiyida68092-del/Journey/releases/tag/v1.0.0)　·　[SHA-256 校验文件](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256)

解压后将 Journey 拖入「应用程序」。当前安装包使用 ad hoc 签名，未经 Apple 公证，macOS 可能阻止打开。也可按下方说明从源码构建。

欢迎页选「先看示例」，划过一本封面，再点开它，把光标停在一张照片上。想看自己的旅途时，再连接系统「照片」或导入文件。

照片分组、封面排版和深度估计在 Mac 上完成。地图和 iCloud 原件可能需要联网，导入与自动归档会在本机保存副本。[了解数据如何处理](PRIVACY.md)

---

<a id="在本机构建"></a>

## 技术实现

Journey 用 SwiftUI 构建界面，通过 PhotoKit 读取授权范围内的照片。

| 体验 | 实现思路 | 源码入口 |
| --- | --- | --- |
| 自动成册 | 结合常去地点、拍摄间隔和移动距离判断跨天行程，用画面指纹和亮度识别近似照片。 | [行程识别](MyApp/JourneyExperience.swift) · [图库分组](MyApp/JourneyLibrary.swift) |
| 杂志封面 | 综合收藏、评分和场景差异选片。结合人脸位置与明暗分布排字，文字和照片各自响应光标。 | [选片](MyApp/JourneyEditions.swift) · [排版](MyApp/JourneyCoverLayout.swift) · [视差](MyApp/JourneyLiveCover.swift) |
| 三维入画 | 优先读取原片深度，缺失时通过 Core ML 运行 Depth Anything V2 Small。Metal 绘制点云，单张照片无法还原被遮挡的景物。 | [深度](MyApp/JourneyDepth.swift) · [渲染](MyApp/PassageRenderer.swift) · [短片导出](MyApp/PassageMovie.swift) |
| 找片与重逢 | 相似搜索比较边缘、色彩和宽高比。重逢匹配相隔至少 30 天、拍摄点相距不超过 150 米的跨旅途照片，降低日常通勤的干扰。 | [检索](MyApp/PhotoCatalog.swift) · [相似度](MyApp/PhotoSimilarity.swift) · [重逢](MyApp/JourneyReunion.swift) |

<a id="build"></a>

<details>
<summary>本地构建、测试与校验</summary>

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

<details>
<summary>演示素材</summary>

头图为示例山景的宣传合成图。封面与专辑动图使用预设光标轨迹驱动 SwiftUI 组件，点云动图来自应用导出的短片。[静态首页](docs/images/library.jpg) · [示例原照](https://www.pexels.com/photo/27586826/)

</details>

[更新记录](CHANGELOG.md) · [参与开发](CONTRIBUTING.md) · [反馈问题](https://github.com/baiyida68092-del/Journey/issues/new/choose) · [安全反馈](SECURITY.md) · [MIT 许可](LICENSE) · [第三方素材与依赖](THIRD_PARTY.md)
