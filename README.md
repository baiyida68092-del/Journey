<h1 align="center">Journey · 一趟旅行，一本能走进去的杂志</h1>

<p align="center"><strong>Journey turns the photos on your Mac into travel magazines you can step inside.</strong></p>

<p align="center">一趟旅行拍了几百张照片，回来想从头看一遍，还得先挑照片、建相册？<br>
Journey 自动把每趟旅行整理成册。翻到喜欢的照片，停下光标，就能走进三维画面。</p>

<p align="center"><a href="#download"><strong>下载 Mac 版 · Download</strong></a>　·　<a href="README.en.md">English README</a></p>

<p align="center"><img src="docs/images/journey-mac.jpg" width="1120" alt="Journey for Mac，屏幕里的山脊在边缘散成光点"></p>

## 📖 每趟旅行，自动成册

*Journey groups your photos by trip. Skim the cover to preview different days.*

连接 Mac 的「照片」，Journey 会根据拍摄时间和沿途的停留地点，把跨了几天、换过城市的行程按天排好。周末看场展、沿街散个步，也有机会单独成册。

<p align="center"><img src="docs/images/covers.gif" width="760" alt="光标划过两本杂志，封面文字与照片分层移动，地点随照片切换"></p>

划过封面，沿途的照片从标题下掠过。Journey 会优先考虑你收藏的照片，尽量从不同日子和场景里挑出最多三张。封面、版式和标题都能自己改。

<br>

## ✨ 走进一张普通照片

*Hover for 2.5 seconds to explore a photo in 3D. Export the moment as an eight-second film.*

打开一册旅途。光标扫过照片，带起几粒光点。**停留 2.5 秒**，画面展开成三维点云。拖一拖，近处的岩壁掠过眼前，远处的山尖几乎没动。

<p align="center"><img src="docs/images/into-the-frame.gif" width="680" alt="近处岩壁与远处山峰随视角移动产生视差，随后回到原片"></p>

普通照片也能试，Journey 会在 Mac 上估算景物的远近。按空格对照原片，或导出一段 **8 秒短片**发给同行的人。

<br>

## 🗺️ 从一个地点、一顿饭，回到整趟旅行

*Browse across trips by place, food or people. Open a photo’s trip to see the rest of that day.*

<p align="center"><img src="docs/images/topics.gif" width="528" alt="光标依次滑过照片地图、美食和人物三个入口"></p>

[系统「照片」](https://support.apple.com/guide/photos/find-and-name-people-and-pets-phtad9d981ab/mac)能按人名找照片。Journey 的「人物」把不同旅程里拍到人的画面放在一起，不用先标注姓名。**一张朋友端着蛋糕的照片，可以同时出现在「美食」和「人物」里。**

- **记得在哪儿**　从照片地图点开一处停留，浏览在那里拍的照片，点旅程名回到当天。
- **记得吃了什么、和谁一起**　在美食或人物专辑里找到那张合照。右键选「查看所属旅程」，就能接着看那顿饭之前和之后去了哪儿。

<br>

## 🌓 同一个地方，两次到访

*Slide between two visits to the same place. Select either date to reopen that trip.*

「重逢」会在不同旅程中，寻找相隔至少 30 天、拍摄地点相距 150 米以内的两张照片。打开「叠看」，拖动分界线对照两次的风景。想多看一会儿，点下方的日期就能回到那天。

<p align="center"><img src="docs/images/reunion.gif" width="480" alt="重逢演示，移动分界线对照同一条街白天和入夜后的样子"><br>
<sub>示例照片与模拟日期 · Sample photos and illustrative dates</sub></p>

<br>

## 🔎 忘了日期，也能找回那一天

*One search brings up the trip, the day and individual photos.*

按 <kbd>⌘</kbd> <kbd>K</kbd>，输入还记得的地名。同一页里，点缩略图能看大图，点拍摄日能回顾当天的行程，点旅程名能打开整册。

<p align="center"><img src="docs/images/kyoto-search.png" width="440" alt="搜索结果同时列出整趟旅途、拍摄日和单张照片"></p>

---

<a id="try"></a>
<a id="download"></a>

## 📥 下载与安装 · Download

**[下载 Journey 1.0.0 for Mac（ZIP）](https://github.com/yida007Pro/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)**　·　[GitHub Releases](https://github.com/yida007Pro/Journey/releases/latest)

Apple 芯片 · macOS 27 或更高版本 · 简体中文界面

解压后将 Journey 拖入「应用程序」。首次打开选「先看示例」，无需授权私人图库。当前版本采用 ad hoc 签名，未经 Apple 公证，macOS 可能阻止打开。

照片整理和深度估计在本机完成。导入或自动归档会保存本地副本，地图和 iCloud 原件可能需要联网。[隐私说明](PRIVACY.md)

<a id="在本机构建"></a>
<a id="build"></a>

## 🛠️ 开发与构建 · Development

SwiftUI · PhotoKit · Vision · Core ML · Metal

<details>
<summary>技术实现与源码入口</summary>

- [行程识别](MyApp/JourneyExperience.swift) 综合常去地点、时间间隔和移动距离，结合画面指纹减少重复照片。
- [封面选片](MyApp/JourneyEditions.swift) 综合收藏、评分和场景差异。[排版](MyApp/JourneyCoverLayout.swift) 考虑人脸和局部明暗，[文字与底图](MyApp/JourneyLiveCover.swift) 分层响应光标。
- [深度估计](MyApp/JourneyDepth.swift) 优先使用原片深度，缺失时通过 Core ML 运行 Depth Anything V2 Small。[Metal 渲染器](MyApp/PassageRenderer.swift) 绘制点云，单张照片无法还原被遮挡的景物。
- [主题专辑](MyApp/JourneyAlbumIndex.swift) 用 Vision 分别判断食物和人物，不记录人物身份。[重逢](MyApp/JourneyReunion.swift) 按地理位置筛选不同旅途中的照片，减少频繁通勤带来的干扰。

</details>

<details>
<summary>本地构建与测试</summary>

安装完整的 Xcode，在仓库根目录运行以下命令。已在 macOS 27.3 和 Xcode 27.3 上验证。

```sh
zsh Tools/build-mac.zsh test
zsh Tools/build-mac.zsh
```

脚本最后会输出应用路径。缺少 Metal Toolchain 时会校验并使用随附的着色器库。修改着色器后需安装该工具链。

</details>

[参与开发](CONTRIBUTING.md) · [MIT 许可](LICENSE) · [第三方声明](THIRD_PARTY.md)
