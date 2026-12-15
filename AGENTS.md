# Redmine Field 项目开发与 Git 提交规则

## Git 提交与推送前置条件（强制规范）

任何向 Git 仓库提交（`git commit`）或推送到远程仓库（`git push`）的操作，**必须且只能在本地通过完整验证后方可执行**。严禁在未经本地测试或测试失败的情况下推送代码。

### 强制前置检查流程：
1. **本地自动化测试**：
   - 运行针对修改模块的单元测试：`flutter test <test_file> --no-pub`；
   - 运行全量冒烟测试与回归测试：`$env:NO_PROXY="localhost,127.0.0.1,::1"; & "D:\DevTools\flutter\bin\flutter.bat" test --no-pub`；
   - 确保 **全部测试用例 100% 通过**。
2. **静态代码分析**：
   - 运行静态代码检查：`flutter analyze --no-pub`；
   - 确保 **0 errors, 0 warnings**。
3. **构建产物验证（如涉及产物提交）**：
   - 若改动需要更新打包产物（如 `build/web/`），必须先在本地成功构建并确认无编译错误：`flutter build web --release`。
4. **仅在上述所有检查均顺利通过后**，方可执行 `git add`、`git commit` 以及 `git push`。

## GitHub Release 原子发布规范

1. 发布新版本时，本地完成前置检查、升级版本号与 `build/web/` 后，只需提交并推送 `main` 分支与 `v*` 标签（例如 `v1.0.4`）。
2. 全部正式 Release 产物统一由 `.github/workflows/release.yml` 一次性原子构建并发布（包含 `redmine-field-<tag>-android.apk`、`redmine-field-<tag>-android-debug.apk` 与一致的 `SHA256SUMS.txt`），**严禁先手动通过 `gh release` 上传本机 APK**，防止与 CI 产物互相覆盖导致客户端下载校验报 `Size mismatch` 或哈希竞态。
3. **iOS 暂不参与自动 CI 与 Release 发布**：为节省 GitHub Actions `macos-latest` 用量，`.github/workflows/build-ios-ipa.yml` 仅保留手动 `workflow_dispatch`，`release.yml` 仅构建与发布 Android 产物。
