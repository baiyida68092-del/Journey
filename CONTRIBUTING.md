# 参与开发

1. Fork 仓库，从 main 建立分支。一次修改聚焦一个问题。
2. 按 README 配置本机环境，执行 `python3 Tools/check-repository.py` 和 `zsh Tools/build-mac.zsh test`。前者检查仓库与资源完整性，后者在 Mac 上运行实际回归测试。
3. 界面改动请检查浅色、深色、键盘操作和减少动态效果。截图只使用示例旅程。
4. 提交 PR 时请描述用户能观察到的变化、测试结果和未覆盖场景。不要提交图库、用户配置、签名证书、DerivedData 或构建产物。

修改 Metal 源码后，用已安装 Metal Toolchain 的 Xcode 重新生成 Release 版 default.metallib，同步更新 Tools/Metal 下的库和校验清单。不要仅更新摘要来绕过校验。

提交自有代码表示同意采用项目的 MIT 许可。引入第三方材料时，请说明来源、许可和必要的署名。
