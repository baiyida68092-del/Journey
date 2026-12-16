# Journey

**把 Mac 里的照片，翻成一册册旅途。**

Journey groups photos into journeys and turns a still image into an interactive 3D point cloud. Built for Apple silicon with SwiftUI, Metal and Core ML. The current interface is in Simplified Chinese.

![Journey 旅途典藏，展示示例旅程的封面、照片地图和专辑](docs/images/library.jpg)

## 第一次打开

1. 从 [Releases](https://github.com/baiyida68092-del/Journey/releases/latest) 下载 [Journey 1.0.0 for Mac](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip)。需要 Apple 芯片和 macOS 27.0 或更高版本。
2. 解压后将 Journey 拖到「应用程序」。这是未经 Apple 公证的 ad hoc 签名版本，macOS 可能阻止打开。也可以按下方步骤从源码构建。
3. 先打开示例旅程，无需授权照片图库。点「体验入画」试试空间效果，再导入照片或连接 Mac 的「照片」。

在同一目录下载对应的 [SHA-256 校验文件](https://github.com/baiyida68092-del/Journey/releases/download/v1.0.0/Journey-1.0.0-macOS-arm64.zip.sha256)，可用下面的命令核对压缩包。

```sh
shasum -a 256 -c Journey-1.0.0-macOS-arm64.zip.sha256
```

## 留意三个细节

- **入画**　在旅途照片流中轻轻扫过照片，观察光标附近的粒子。悬停片刻进入三维空间，也可以直接点「入画」。单张照片的推断深度会有误差。
- **换个名字**　右键点击旅途封面，比较三个标题的实际排版。保存后手动选择优先。还可以改版式、写题记、加书签。
- **重逢**　换一个角度翻照片。沿着地图回到去过的地方，或从人物、美食、日历与收藏找回某个瞬间。

![从同一次散步里挑选三个不同的标题](docs/images/titles.png)

## 在本机构建

使用 Apple 芯片 Mac 和完整的 Xcode。验证环境为 Xcode 27.3、macOS 27.3。在仓库根目录执行。

```sh
zsh Tools/build-mac.zsh test
zsh Tools/build-mac.zsh
```

最后一行会打印 Journey.app 路径。也可打开 `Journey.xcodeproj`，选择 `MyApp` 和 My Mac。直接编译着色器需要 Metal Toolchain，脚本在缺少它时会校验并使用随附的 Metal 库。修改着色器后需安装工具链重新构建。

运行 `zsh Tools/package-mac.zsh` 可在 `dist/` 生成 Apple 芯片版本、校验文件，并验证解压后的签名。代码仓库不存放编译出的应用和安装包。

## 数据与许可

旅途命名、场景分类和深度估计在本机处理。地图和 iCloud 照片可能联网。详见[隐私说明](PRIVACY.md)。

[MIT](LICENSE) 适用于 Journey 自有代码。示例摄影、模型、色板、地名和地图数据分别遵循[第三方条款](THIRD_PARTY.md)。

[版本记录](CHANGELOG.md) · [参与开发](CONTRIBUTING.md) · [安全反馈](SECURITY.md)
