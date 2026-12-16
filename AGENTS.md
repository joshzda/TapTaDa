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

- 版本只维护在 `Resources/Info.plist`。正式版本从 `1.0.0` 开始。只有用户明确要求发布时，才能更改 `CFBundleShortVersionString` 或移除 beta 标记。开发、测试、打包和提交代码都不代表发布。
- 开发阶段可单独递增 `TapTaDaBeta` 正整数序号，例如 `1.0.0 beta 1` → `1.0.0 beta 2`。重复构建无需改号。`CFBundleVersion` 是独立的内部构建号。
- 首次正式发布保留 `1.0.0`，移除 `TapTaDaBeta`。以后在明确发布时，小修复、样式或动效微调只增加第三位，较大的功能或交互调整增加第二位并将第三位归零。
- GitHub 操作优先使用 `gh`。PR 交由人工审核。不得代为批准、自动合并或绕过审核。人工审核通过且维护者明确授权后方可合并。
