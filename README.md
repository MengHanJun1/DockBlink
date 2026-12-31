<p align="center">
  <img src="Docs/Images/Icon.png" width="112" height="112" alt="DockBlink">
</p>

<h1 align="center">DockBlink</h1>

<p align="center"><strong>鼠标停在 Dock 图标上，看清窗口，点选切换。</strong></p>

<p align="center">
  macOS 15+　·　Swift / AppKit / SwiftUI　·　<a href="LICENSE">MIT</a>　·　<a href="README.en.md">English</a>
</p>

![鼠标悬停在 Studio 图标上，DockBlink 展示三个可单独选择的文档窗口](Docs/Images/Preview.png)

<p align="center"><sub>使用真实预览面板与模拟文档制作的示意图。</sub></p>

开着五个 Finder 窗口，想回到其中一个？把指针移到 Finder 的 Dock 图标，等缩略图出现，点一下目标窗口。DockBlink 会尝试只把选中的窗口带到前台。

DockBlink 是一个原生 macOS 菜单栏工具。它保留系统 Dock 的点击、拖拽和右键菜单，也不会接管 Command–Tab。

## 使用体验

- **按窗口预览**　每个独立窗口有自己的标题和缩略图。窗口增减时，面板会随之更新。浏览器标签页不单独列出。
- **悬停不抢焦点**　面板跟随 Dock 的实际位置，在底部、左侧或右侧展开。指针移入面板后保持显示，离开后自动收起。
- **选择指定窗口**　用辅助功能对象定位目标。若窗口已最小化，点击后尝试恢复。目标已关闭时取消操作，不会改选同名窗口。
- **按需取图**　只在需要预览时获取单窗口静态图。捕获失败时仍可按标题切换。

## 实际效果

把鼠标停在 Chrome 图标上，四个窗口同时出现在 Dock 上方。最左边的缩略图里，正是 DockBlink 自己的发布页。

![DockBlink 在 macOS Dock 上方显示四个 Chrome 窗口的实际截图](Docs/Images/Chrome.jpg)

<p align="center"><sub>为保护隐私，截图发布前已对部分内容和标题打码。日常使用时，DockBlink 不会自动打码。</sub></p>

## 从源码安装

需要 macOS 15 或更高版本，以及支持 macOS 15 SDK 的 Xcode Command Line Tools 或完整 Xcode。项目没有第三方运行时依赖，无需付费开发者账号。已在 Apple Silicon 上验证命令行构建。

1. 如果尚未安装命令行工具，在终端执行 `xcode-select --install`，按系统提示完成安装。
2. 下载并解压源码，或克隆本仓库。在包含 `DockBlink.xcodeproj` 的目录中执行以下命令。

```sh
./Scripts/build.sh
./Scripts/install.sh
open /Applications/DockBlink.app
```

构建产物位于 `build/<版本号>/DockBlink.app`。安装脚本需要对 `/Applications` 有写入权限。更新前请先从菜单栏退出 DockBlink，脚本会将旧版备份到 `build/previous.*/DockBlink.app.zip`。也可将构建产物复制到用户的 `~/Applications` 目录，再从该位置启动和授权。

## 首次使用

打开 DockBlink，点击菜单栏的**小猫**进入「设置与权限」。如果找不到图标，重新打开应用也可以进入设置。

| 系统权限 | 用途 | 未授权时 |
| --- | --- | --- |
| 辅助功能 | 识别 Dock 图标、获取窗口列表、切换到指定窗口 | 暂停 Dock 预览 |
| 屏幕录制 | 生成其他应用的窗口缩略图 | 辅助功能已授权时仍可使用标题列表 |

在「系统设置 → 隐私与安全性」中为实际运行的 DockBlink 开启对应权限。按 macOS 提示退出并重新打开应用。应用内界面目前使用简体中文。

菜单栏可暂停或恢复预览。「预览」页可调整悬停延迟（默认 200 ms）、关闭延迟（180 ms）、卡片宽度（240 pt）和整体圆角（14 pt），也可以关闭缩略图、隐藏单窗口应用或不显示已最小化的窗口。「排除应用」页可让指定应用只保留原生 Dock 行为。

## 隐私

窗口图像只在本机内存中短暂缓存，不写入磁盘。DockBlink 不持续录制桌面，不采集音频，不上传窗口内容，也不接入遥测。偏好设置只保存在本机。无需输入监控、完全磁盘访问或系统安全设置变更。

## 常见问题

**系统开关已开，为什么应用仍提示未授权？**

本地构建默认使用 ad hoc 签名。重新编译后，macOS 可能仍保留旧构建的授权记录。在项目根目录运行 `./Scripts/lab.sh status`，可查看 `/Applications/DockBlink.app` 实际获得的权限。先退出应用，再仅在失效的权限页移除旧条目，重新添加当前安装包。保留已经生效的权限。

**为什么个别窗口只有标题？**

两个同名窗口完全重叠、系统限制捕获、窗口最小化或应用隐藏时，可能无法安全配对或获得新图。此时会显示上次有效的预览或占位图。遇到重名重叠，可将其中一扇窗口稍微移开后再次悬停。

**能否保证只前置一个窗口？**

DockBlink 优先操作目标窗口。取消隐藏是应用级行为，全屏、跨 Space、台前调度和目标应用自身的行为也可能影响焦点与层级。DockBlink 不会为了模拟单窗口切换而移动或最小化其他窗口。

## 参与开发

运行 `./Scripts/test.sh` 可以检查窗口匹配、悬停时序、布局和缓存逻辑。Xcode 构建、集成测试及问题反馈说明见 [开发指南](Docs/Development.md)。报告问题时请隐去窗口标题、网页地址和个人文件名。

## 致谢与许可

技术调研参考了 [DockDoor](https://github.com/ejbills/DockDoor)、[AltTab](https://github.com/lwouis/alt-tab-macos) 和 [Rectangle](https://github.com/rxhanson/Rectangle)。应用使用 macOS 公开接口独立实现。

本项目采用 [MIT 许可证](LICENSE)。
