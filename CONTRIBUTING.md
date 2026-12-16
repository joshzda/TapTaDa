# 参与 TapTaDa

欢迎提交可以复现的错误、交互建议和小范围改进。可以用中文或英文交流。讨论时请聚焦实际行为和具体方案，尊重不同的操作习惯和无障碍需求。

## 反馈问题

请先搜索[已有问题](https://github.com/joshzda/TapTaDa/issues)。提交新问题时，附上设置页底部的版本号、macOS 版本、机型架构和最短复现步骤。涉及翻页或拖动时，请说明是鼠标还是触控板、松手时机、显示器配置和网格大小。涉及安全或隐私的问题请参阅 [SECURITY.md](SECURITY.md)。

## 开发环境

在 macOS 上使用 Swift 5.10 或更高版本，可以直接用 Xcode 打开 `Package.swift`。在仓库根目录运行以下命令。

```sh
swift test
./Scripts/build.sh
```

构建脚本会写入 `dist/macOS/TapTaDa.app` 并校验本地签名。若正在运行此路径下的应用，请先退出。调试登录项、程序坞行为和版本显示时，使用打包后的应用。不同副本默认共享同一份本机存档，测试导入、还原或迁移时请使用临时存储。

| 位置 | 职责 |
| --- | --- |
| [TapTaDaCore](Sources/TapTaDaCore) | 扫描应用、只读导入、布局模型、搜索和持久化 |
| [TapTaDa](Sources/TapTaDa) | AppKit 入口、启动台、偏好设置、系统集成 |
| [Tests](Tests/TapTaDaTests) | XCTest 用例、模拟数据和可选的本机测试 |
| [Resources](Resources) 和 [Scripts](Scripts) | 版本元数据、图标生成与应用打包 |

### 本机开发签名

在 Xcode 的 Settings → Accounts 中登录 Apple 账号，免费账号可使用 Personal Team。通过 Xcode 自动签名或 Manage Certificates 创建 Apple Development 证书。证书和私钥留在本机钥匙串，仓库和 CI 均无需个人凭据。

- `./Scripts/build.sh` 默认自动选择唯一有效的 Apple Development 签名身份。无开发证书时，首次构建可使用 Ad Hoc。自动更新已有开发签名的应用时，如果证书失效或团队变化，脚本会保留原应用并报错。
- `TAPTADA_SIGNING_IDENTITY=development ./Scripts/build.sh` 强制要求有效的开发签名。
- 有多个开发身份时，用 `security find-identity -v -p codesigning` 查找对应的 SHA-1 指纹，在本机通过 `TAPTADA_SIGNING_IDENTITY` 指定。不要将个人账号或证书信息写入项目文件。
- 在干净的检出目录中，`TAPTADA_SIGNING_IDENTITY=- ./Scripts/build.sh` 可显式使用 Ad Hoc，适用于不持有私钥的 CI。

当前 macOS 应用没有使用需要授权描述文件的受限权限。开发证书到期后请在 Xcode 中使用原团队续签，并保持应用标识 `com.joshzda.taptada` 不变。开发签名用于本机开发和测试，对外分发安装包需要另外规划 Developer ID 签名和公证。

### 本机专项测试

默认测试跳过依赖本机环境的采样。以下命令可按需单独运行，部分测试需要已有存档和可用显示器。预览包含应用列表、图标和壁纸，输出请留在 `.build/` 内。翻页采样需要 macOS 14 或更高版本，并且存档中至少有两页应用。

```sh
# 本机搜索、存档读取和视图准备耗时
TAPTADA_BENCHMARK=1 swift test -c release --filter PerformanceTests

# 在桌面层采样翻页、图标让位和拖入文件夹时的图层位置
TAPTADA_MOTION=1 swift test -c release --filter 'PageAnimationTests|ReorderTests|FolderAnimationTests'

# 渲染启动台、壁纸和设置页，文件仅供本地检查
TAPTADA_PREVIEWS="$PWD/.build/previews" swift test -c release --filter 'RenderTests|WallpaperTests|SettingsTests'
```

动画测试测量图层位置，不能直接反映屏幕实际帧率。修改手势时还请手动检查慢拖、快速反向、松手和动画中途重新按下。

## 提交 Pull Request

1. 从最新的 `main` 建立分支。较大的交互改动建议先在 Issue 里对齐使用场景。
2. 尽量让一次提交只解决一个问题，按需补上回归测试和文档。请使用模拟数据，保留旧布局的读取兼容性。
3. 只暂存相关文件，用 `git diff --cached --check` 和 `git diff --cached` 检查改动。不要上传真实存档、系统数据库、签名文件、构建产物或未脱敏的录屏。
4. 在 PR 中写明变更原因、验证方法和已知限制。CI 会在 macOS 上执行默认测试和打包校验。所有 PR 都需人工审核后再由维护者决定是否合并。

## 版本规则

`Resources/Info.plist` 是版本信息的唯一来源。正式版本从 `1.0.0` 开始，只有维护者明确要求发布时才调整正式版本号。开发、测试、打包和普通 PR 均保留当前正式版本号。

开发阶段可单独递增 `TapTaDaBeta` 整数，例如从 `1.0.0 beta 1` 到 `1.0.0 beta 2`。设置和“关于 TapTaDa”都会显示 beta 序号。首次正式发布时移除 `TapTaDaBeta`，保留 `1.0.0`，后续发布遵循下表。

| 变更 | 对外版本 `CFBundleShortVersionString` |
| --- | --- |
| 修复问题、微调样式或动画 | 第三位加一，如 `1.0.0` → `1.0.1` |
| 较大的功能或交互调整 | 第二位加一，第三位归零，如 `1.0.1` → `1.1.0` |

内部构建号 `CFBundleVersion` 在每次发布时独立递增。发布前核对设置页脚和“关于 TapTaDa”中的版本，确认构建产物与个人数据都没有进入源码仓库。
