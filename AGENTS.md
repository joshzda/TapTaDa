# TapTaDa 开发约定

## 项目结构

- `Package.swift` 定义 macOS 13+ 的 SwiftPM 工程。`Sources/TapTaDa/main.swift` 是应用入口。
- `Sources/TapTaDa/App` 管理应用生命周期、窗口和布局协调。`Launcher` 处理视图、交互和动画，`Settings` 管理偏好设置，`System` 封装快捷键、手势和壁纸接口。
- `Sources/TapTaDaCore` 负责应用目录、搜索、布局、导入和持久化。这里不依赖可执行目标。
- `Tests/TapTaDaTests` 同时覆盖两个目标。测试用 `Fixtures.swift` 构造数据，文件操作使用临时目录。
- `Resources/Info.plist` 保存应用元数据。`Scripts/build.sh` 构建并签名，`Scripts/Icon.swift` 生成应用图标。

## 修改与验证

- 保持品牌名 `TapTaDa` 和标识 `com.joshzda.taptada` 一致。旧标识与旧目录名用于迁移，修改时保留已有存档和偏好。
- 导入系统 Launchpad 数据库仅可只读。布局迁移、隐藏和恢复操作要有回归测试。隐藏应用不会移动原文件。
- 界面使用 AppKit 系统控件、语义颜色和中文文案。修改交互时检查键盘操作、取消手势和“减弱动态效果”。
- 代码变更后运行 `swift test`。涉及打包时，在独立的构建目录或干净检出中运行 `./Scripts/build.sh`，避免覆盖正在运行的应用。按需执行[本机测试](CONTRIBUTING.md#本机专项测试)。
- 本机打包默认使用唯一有效的 Apple Development 身份，严格验证时设置 `TAPTADA_SIGNING_IDENTITY=development`。CI 显式使用临时签名。更改签名或标识时必须验证已有偏好、存档和重复启动，避免在项目中保存团队或证书信息。
- 提交前检查 `git diff --cached --check` 和 `git diff --cached --stat`，逐项检查新增文件。预览图、真实布局与图标、日志、签名凭据、`.build/` 和 `dist/` 均留在本机。

## 版本和协作

- 版本只维护在 `Resources/Info.plist`。用户要求向 `main` 提 PR 或将改动合入 `main` 时，按发布准备处理。提交审核前核对最新发布版本和 `main`，在同一个 PR 中更新对外版本号 `CFBundleShortVersionString` 和内部构建号 `CFBundleVersion`，不要等合并后再补版本 PR。同一版本的改动只递增一次，审核修改和后续发布沿用已准备的版本号。
- 正式版本从 `1.0.0` 开始。小修复、样式或动效微调只增加第三位，较大的功能或交互调整增加第二位并将第三位归零。每个新发布版本的内部构建号独立加一。转为正式版时移除 `TapTaDaBeta`。
- 日常开发、测试、打包和普通提交保持版本不变。仅在用户要求调整 beta 时递增 `TapTaDaBeta` 正整数序号，例如 `1.0.0 beta 1` → `1.0.0 beta 2`。
- GitHub 操作优先使用 `gh`。PR 交由人工审核。不得代为批准、自动合并或绕过审核。人工审核通过且维护者明确授权后方可合并。

## DMG 与 GitHub Releases

- 只有用户明确要求发布后，才能创建或推送版本标签、创建或发布 Release（包括草稿和预发行版）。推送代码、创建 PR、审核或合并均不代表发布授权。
- [常规 CI](.github/workflows/ci.yml) 只测试和验证应用包。[发布流程](.github/workflows/release.yml) 只监听 `release.published`，包括正式版和预发行版。提交、PR、单独推送标签、保存草稿和编辑说明都不会触发打包。不要增加手动或定时发布入口。
- 发布前核对标签指向包含发布流程且经过审核的提交。标签、Release 类型和 `Resources/Info.plist` 必须一致，例如 `v1.0.0-beta.1` 对应预发行版，`v1.0.0` 对应无 beta 标记的正式版。脚本只读版本信息。
- 本机沿用 Apple Development。发布用 [Scripts/package-release.sh](Scripts/package-release.sh) 单独构建 arm64 和 x86_64 通用应用，强制 Ad Hoc 签名，不导出开发证书、私钥或团队信息。不要将安装包标为已公证。
- 构建任务只读仓库。仅上传任务可以写入已发布的 Release，附件限于 `TapTaDa-<版本>.dmg` 和同名 `.dmg.sha256`。失败时先查明原因，优先重跑失败任务，不覆盖已有附件。详见[发布和校验](CONTRIBUTING.md#发布和校验)。
