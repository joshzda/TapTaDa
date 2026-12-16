<p align="center">
  <img src="docs/images/taptada.png" width="96" height="96" alt="TapTaDa 应用图标">
</p>

<h1 align="center">TapTaDa</h1>

<p align="center">用熟悉的启动台布局，在 Mac 上查找、整理和打开应用。</p>

<p align="center">
  A native macOS app launcher with paged grids, drag-and-drop folders, and Pinyin search.<br>
  The interface is in Simplified Chinese.
</p>

<p align="center">
  <a href="docs/usage.md">使用指南</a> ·
  <a href="CONTRIBUTING.md">参与开发</a> ·
  <a href="https://github.com/joshzda/TapTaDa/issues/new/choose">报告问题</a> ·
  <a href="LICENSE">MIT 许可</a>
</p>

![TapTaDa 启动台首页，顶部是搜索栏，下方按七列排列常用应用和文件夹，底部显示分页圆点](docs/images/launcher.png)

## 为什么做 TapTaDa

升级到 macOS Tahoe 26 后，我用了很多年的启动台（Launchpad）不见了。找应用时，我开始更多地用“聚焦”搜索。可我经常记得一个应用的图标长什么样，甚至记得它在第几页、哪个文件夹里，偏偏想不起它叫什么。

我还是喜欢以前那样，唤出启动台，翻到熟悉的那一页，看到图标就点开。所以我做了 TapTaDa。

## 能做什么

- **自动读取原有布局** 首次启动且没有 TapTaDa 存档时，应用会尝试以只读方式从系统启动台导入分页、文件夹和图标顺序。如果无法导入，就扫描应用程序目录，生成新布局。
- **键入即查** 按应用名称、文件名、拼音或首字母搜索。例如，输入 `xtsz` 可以找到“系统设置”。
- **拖动整理** 轻扫触控板或拖动空白处翻页。拖着应用停在文件夹上方，等文件夹展开后再放到指定位置。
- **按习惯唤出** 支持全局快捷键、程序坞、菜单栏和触发角。网格大小、显示器和动画速度都可调整。

## 系统要求

TapTaDa 是为升级到 **macOS Tahoe 26 或更高版本** 后，依然喜欢用启动台翻页找应用的人做的。

如果你还在用 macOS 13、14 或 15，可以继续用系统自带的启动台。想保留原来的布局，建议在**升级前**先打开 TapTaDa，核对分页、文件夹和图标位置。首次导入后，系统启动台里的改动不会自动同步到 TapTaDa。

- **最低系统版本** macOS Ventura 13.0。
- **处理器** Apple 芯片（M1 及后续 M 系列，`arm64`）或 Intel 处理器（`x86_64`）。
- **安装包** 两种架构共用一个通用 DMG（Universal 2）。在 Apple 芯片 Mac 上可原生运行，无需 Rosetta 2。

## 从安装包运行

从 [GitHub Releases](https://github.com/joshzda/TapTaDa/releases) 下载同一版本的 `.dmg` 和 `.dmg.sha256`，放在同一个文件夹中。在该文件夹中核对下载文件，以下以 `1.0.0` 为例。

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

上述命令默认只为当前架构构建应用包。本机有唯一可用的 Apple Development 身份时会自动签名，没有证书时首次构建使用临时签名。详见[本机开发签名](CONTRIBUTING.md#本机开发签名)。本地构建未经 Developer ID 签名和公证。要长期使用，可退出后将 `dist/macOS/TapTaDa.app` 复制到“应用程序”，再设置程序坞图标或登录时启动。

## 常用操作

| 操作 | 方法 |
| --- | --- |
| 显示或隐藏 | 默认按 ⌥ 空格。如果组合已被占用，会尝试 ⌃ ⌥ 空格 |
| 切换页面 | 左右轻扫、拖动空白处，或按 ⌘ ← / → |
| 搜索并打开 | 直接输入，方向键选择，Return 打开，⌘ Return 在访达中显示 |
| 设置与版本 | 点按搜索栏右侧的齿轮或按 ⌘ ,。每页底部都显示版本号 |
| 返回或退出 | Esc 逐层返回，⌘ Q 完全退出 |

## 数据和兼容性

布局、隐藏记录和图标保存在本机的 `~/Library/Application Support/TapTaDa/`。TapTaDa 独立保存后续调整，不会回写系统启动台数据库。

**备份需要手动复制存档。** TapTaDa 目前不支持在应用内导入或导出布局文件。要备份，请在“设置 → 应用管理”中点按“在访达中显示”，退出 TapTaDa 后复制整个存档文件夹。详见[备份与恢复](docs/usage.md#备份与恢复)。

全局四指捏合使用非公开系统接口，默认关闭。动态壁纸可能显示为静态背景。详见[手势和兼容性](docs/usage.md#手势和兼容性)。本项目由社区独立开发，与 Apple 无隶属关系。

## 参与项目

运行 `swift test` 执行默认测试。提交更改前请阅读[贡献指南](CONTRIBUTING.md)。涉及安全或隐私的问题请按[安全报告指南](SECURITY.md)私下反馈。代码采用 [MIT 许可证](LICENSE)。
