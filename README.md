<p align="center"><img src="docs/images/journey-mac.jpg" width="1280" alt="Journey for Mac 宣传图，多洛米蒂的山脊在 Mac 屏幕边缘散成光点"></p>

<p align="center"><strong>Journey 把 Mac 里的照片编成旅途杂志。在封面上就能翻完三天的京都。</strong></p>

<p align="center"><a href="https://github.com/baiyida68092-del/Journey/releases/latest"><b>下载 Mac 版</b></a>　·　<a href="#try">先看示例</a>　·　<a href="README.en.md">English</a><br>
<sub>Apple 芯片 · macOS 27 及以上 · 简体中文 · MIT 开源</sub></p>

<p align="center"><img src="docs/images/covers.gif" width="800" alt="光标划过上海和京都两本旅途杂志。标题和底图错开移动，京都的封面依次露出伏见稻荷、东山和祇园。"></p>

看右边那本《京都秋日》。从左往右划，伏见稻荷的朱红屋檐、东山的秋叶、祇园的暮色从字底下掠过。仔细看，**连封面下的小地名也跟着换了。**

封面最多放三张照片。你收藏过的照片更容易被选中。要是连拍了十几张相似的塔，Journey 会尽量给别的日子、别的风景留个位置。排字时，也会看看画面里有没有人脸，尽量把字让开。

## 光标停一下，走进山里

<p align="center"><img src="docs/images/into-the-frame.gif" alt="多洛米蒂的近处岩壁移出视野，草坡和远山在三维点云中分开，最后回到原照" width="720"></p>

打开旅途，光标扫过照片会带起几粒光点。在同一个地方停 **2.5 秒**，光点散开，照片就展开成三维点云。

试试盯着左边的岩壁，拖动一下。岩壁从眼前掠过去，远处的山尖几乎没动。按一下空格看原片，再按一下，回到刚才的位置。

普通照片也能玩。Journey 在 Mac 上估算景物的远近，有可用的原始深度数据就优先用它。上面这段动图来自「导出入画短片」。想发给朋友，存成 **8 秒的 MP4** 就行。[看这张原照](https://www.pexels.com/photo/27586826/)

## 「上次来，这里有棵树吗？」

有些照片，隔几年再看才有意思。比如又走到同一个街角，店招换了，树长高了。你记得在那里拍过一张，至于哪一年，早忘了。

在自己的图库里，两趟旅途相隔至少 30 天，照片的拍摄地点相距 150 米以内，就有机会在主页看到「重逢」。打开「叠看」，把中间的线左右拖一拖。想知道当时还拍了什么，点下面的日期就能回到那天。

## 只记得东山那座塔

在示例里按 <kbd>⌘</kbd> <kbd>K</kbd>，输入 `京都`，76 张照片里还剩 11 张。加上 `东山`，只剩 4 张。

<p align="center"><img src="docs/images/kyoto-search.png" width="572" alt="搜索京都 东山，同一页里可以打开整趟旅途、拍摄当天或单张照片"></p>

发张照片给朋友，点缩略图就好。要是朋友问「那天还去了哪儿？」，点上面的「东山」，整天的照片都在。

<p align="center"><img src="docs/images/topics.gif" width="528" alt="光标依次滑过照片地图、美食、人物，折叠地图抬起，甜点盘转动，两张相纸展开"></p>

记得那块草莓蛋糕，忘了店名？打开「美食」找找。朋友端着蛋糕的那张合照，可能在「人物」里也有一份。

### 拍了很多，回家慢慢挑

Mac 的「照片」照常保管原片。Journey 整理时会跳过识别出的截屏，遇到很相似的照片，优先留意你收藏过的那张。

- **同一个角度拍了好几张**，打开其中一张，选「寻找相似照片」，按构图和颜色找相近的画面。
- **昨晚挑到一半**，今天在「照片浏览」里选「未挑片」接着挑。可以批量入选、略过，最后只看入选里四星及以上的照片。
- **想把这趟留着以后看**，点封面下的书签。下次打开，还能接着上次读到的那一天。

<a id="try"></a>

## 第一次打开，先看示例

[下载 Journey 1.0.0](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)　·　[版本说明](https://github.com/baiyida68092-del/Journey/releases/tag/v1.0.0)　·　[SHA-256 校验文件](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256)

解压后将 Journey 拖入「应用程序」。当前安装包使用 ad hoc 签名，未经 Apple 公证，macOS 可能阻止打开。也可以按下方步骤自行构建。

欢迎页选「先看示例」，无需开放私人图库。可以先点「体验入画」，也可以直接试试上面的搜索。准备好后，再导入文件或连接系统「照片」。

**照片整理、封面排版和深度估计都在 Mac 上完成。** 获取 iCloud 原件和地图时可能联网。[查看隐私说明](PRIVACY.md)

<details>
<summary>开发者入口 · 构建、测试与校验</summary>

头图是用示例山景制作的 Mac 宣传图。封面和专辑动图由 Journey 的 SwiftUI 组件按预设光标轨迹渲染。[静态首页](docs/images/library.jpg) · [封面选片](MyApp/JourneyEditions.swift) · [文字与照片视差](MyApp/JourneyLiveCover.swift) · [重逢匹配](MyApp/JourneyReunion.swift)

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
