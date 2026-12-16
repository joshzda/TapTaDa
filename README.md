# TapTaDa

**用熟悉的启动台布局，在 Mac 上查找、整理和打开应用。**

A native macOS app launcher with paged grids, drag-and-drop folders, and Pinyin search. The interface is in Simplified Chinese.

[使用指南](docs/usage.md) · [参与开发](CONTRIBUTING.md) · [报告问题](https://github.com/joshzda/TapTaDa/issues/new/choose) · [MIT 许可](LICENSE)

## 能做什么

- **沿用原来的布局** 首次启动时尝试只读导入系统 Launchpad 的分页、文件夹和图标顺序。没有可用数据时，自动扫描应用程序目录。
- **键入即查** 按应用名称、文件名、拼音或首字母搜索。例如，输入 `xtsz` 可以找到“系统设置”。
- **拖动整理** 轻扫触控板或拖动空白处翻页。拖着应用停在文件夹上方，等文件夹展开后再放到指定位置。
- **按习惯唤出** 支持全局快捷键、程序坞、菜单栏和触发角。网格大小、显示器和动画速度都可调整。

## 从安装包运行

有可用版本时，在 [GitHub Releases](https://github.com/joshzda/TapTaDa/releases) 下载同一版本的 `.dmg` 和 `.dmg.sha256`，放在同一个文件夹中。安装包支持 macOS 13 及以上的 Apple Silicon 和 Intel Mac。在该文件夹中核对下载文件，以下以 `1.0.0` 为例。

```sh
shasum -a 256 -c TapTaDa-1.0.0.dmg.sha256
```

看到 `OK` 后打开 DMG，将 TapTaDa 拖到“应用程序”。校验值用于检查文件完整性。应用使用 Ad Hoc 临时签名，未经 Developer ID 签名或 Apple 公证，macOS 首次打开时可能会拦截。请只安装来源可信的文件。

## 从源码运行

需要 macOS 13 或更高版本、Swift 5.10 或更高版本，以及包含 macOS SDK 的 Xcode 或命令行工具。项目使用 Swift Package Manager 和系统框架，无第三方 Swift 包依赖。

```sh
git clone https://github.com/joshzda/TapTaDa.git
cd TapTaDa
./Scripts/build.sh
open dist/macOS/TapTaDa.app
```

构建脚本生成当前架构的应用包。本机有唯一可用的 Apple Development 身份时会自动签名，没有证书时首次构建使用临时签名。详见[本机开发签名](CONTRIBUTING.md#本机开发签名)。本地构建未经 Developer ID 签名和公证。要长期使用，可退出后将 `dist/macOS/TapTaDa.app` 复制到“应用程序”，再设置程序坞图标或登录时启动。

## 常用操作

| 操作 | 方法 |
| --- | --- |
| 显示或隐藏 | 默认按 ⌥ 空格。如果组合已被占用，会尝试 ⌃ ⌥ 空格 |
| 切换页面 | 左右轻扫、拖动空白处，或按 ⌘ ← / → |
| 搜索并打开 | 直接输入，方向键选择，Return 打开，⌘ Return 在访达中显示 |
| 设置与版本 | 点按搜索栏右侧的齿轮或按 ⌘ ,。每页底部都显示版本号 |
| 返回或退出 | Esc 逐层返回，⌘ Q 完全退出 |

## 数据和兼容性

布局、隐藏记录和图标保存在本机的 `~/Library/Application Support/TapTaDa/`。TapTaDa 独立保存后续调整，不会回写系统启动台数据库。**如果准备升级系统并保留旧布局，请先在旧系统上运行一次并[备份存档](docs/usage.md#备份与恢复)。**

全局四指捏合使用非公开系统接口，默认关闭。动态壁纸可能显示为静态背景。详见[手势和兼容性](docs/usage.md#手势和兼容性)。本项目由社区独立开发，与 Apple 无隶属关系。

## 参与项目

运行 `swift test` 执行默认测试。提交更改前请阅读[贡献指南](CONTRIBUTING.md)。涉及安全或隐私的问题请按[安全报告指南](SECURITY.md)私下反馈。代码采用 [MIT 许可证](LICENSE)。
