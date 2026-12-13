# Redmine 现场巡检移动端 (Redmine Field · Android & iOS)

专为工程现场巡检、质量与安全尾项（Punch List）排查打造的跨平台移动端客户端（Android / iOS），直接连接自建 Redmine 服务器，支持动态自定义字段解析、HTML 表单权限回退、现场拍照标注、双模语音录入与弱网离线草稿箱。

- **统一应用标识（Application ID / Bundle ID）：** `site.pigoc.redmineField`
- **桌面显示名称：** `Redmine 现场巡检`（简体中文）/ `Redmine Field`（English）
- **安装包下载：** 前往本仓库 **Releases** 页面（标签 `v1.0.0` 及后续版本）获取最新正式签名 Android `.apk` 与 iOS `.ipa`。

---

## 目录

- [核心特性](#核心特性)
- [目录结构与代码架构](#目录结构与代码架构)
- [本地开发环境配置](#本地开发环境配置)
- [构建与签名发布](#构建与签名发布)
- [CI/CD 自动化流水线与 Secrets 说明](#cicd-自动化流水线与-secrets-说明)
- [文档导航](#文档导航)

---

## 核心特性

1. **多实例与双模式认证**
   - 支持同时管理多个 Redmine 站点，支持 **API Key** 与 **账号密码（Basic Auth）** 登录，支持局域网 `http://` 明文及自签名 HTTPS 证书开关。
2. **动态表单与非管理员权限兼容**
   - 自动按项目与跟踪（Tracker）过滤自定义字段，依据 `field_format == "attachment"` 自动绑定 `As-found picture`（整改前照片）与 `Closed picture`（整改后照片）。
   - 针对普通非管理员账号调用 `/custom_fields.json` 返回 `403` 的场景，自动抓取并解析网页端 `/projects/<id>/issues/new` 与 `/issues/<id>/edit` HTML 表单结构，恢复必填标记与下拉选项列表。
   - 捕获 HTTP `422` 校验失败响应，提取缺失字段并本地记忆为该项目/跟踪的必填项。
3. **现场拍照、红笔标注与工程水印**
   - 自动执行 EXIF 方向校正与 JPEG 压缩（默认最大边长 1600px），内置矩形、圆圈、箭头、自由画笔缺陷标注工具及可开关中文工程时间戳水印。
4. **双模语音转文字录入**
   - 支持设备端系统语音识别实时上屏，也支持在设置中配置 **OpenAI Whisper 兼容接口**（如硅基流动）或 **Google Gemini API** 进行高精度工程术语转写。
5. **一键拍照闭环与离线草稿箱（Offline Outbox）**
   - 列表与详情页支持一键「拍照闭环」，默认切换状态为 `Completed`（待验证）并绑定整改后照片。
   - 弱网或离线时可保存新建/闭环草稿至本地 SQLite，恢复网络后批量同步；已上传图片缓存 `upload token`，重试不重复上传。
6. **多语言界面**
   - 支持简体中文、繁體中文、English 实时切换（`lib/l10n/app_localizations.dart`）。

---

## 目录结构与代码架构

```text
redmine-field/
├── .github/workflows/
│   ├── build-android-apk.yml     # Push 自动构建正式签名 Android APK
│   ├── build-ios-ipa.yml         # Push 自动构建无签名 iOS IPA
│   └── release.yml               # 推送 v* 标签自动双端打包并发布 GitHub Release
├── android/                      # Android 原生工程配置（Kotlin / Gradle KTS）
│   ├── app/build.gradle.kts      # applicationId = "site.pigoc.redmineField"
│   └── key.properties.example    # 本地正式签名配置模板
├── ios/                          # iOS 原生工程配置（Swift / Xcode）
│   └── Runner/
│       ├── Info.plist            # 相机/相册/麦克风/语音权限与 NSAppTransportSecurity
│       ├── en.lproj/             # 英文应用名称本地化
│       └── zh-Hans.lproj/        # 简体中文应用名称本地化（Redmine 现场巡检）
├── lib/
│   ├── main.dart                 # 应用入口与主题/语言根容器
│   ├── data/
│   │   ├── api/                  # RedmineApiClient（Dio 封装、分页抓取、附件上传）
│   │   ├── local/                # AppDatabase（SQLite：服务器、元数据缓存、离线草稿）
│   │   └── models/               # 领域模型（RedmineIssue、OutboxDraft、动态字段匹配）
│   ├── l10n/                     # 三语本地化文案（zh-Hans / zh-Hant / en）
│   ├── providers/                # Riverpod 状态管理与依赖注入
│   ├── services/                 # 离线同步队列、图片压缩水印处理、双模语音识别
│   ├── ui/
│   │   ├── screens/              # 服务器管理、我的任务、问题列表/详情/新建/编辑/闭环、草稿箱、设置
│   │   └── widgets/              # 鉴权图片组件、可搜索选择器、语音输入框
│   └── utils/                    # 历史记录格式化、HTML 表单解析器、422 校验提取器
├── test/                         # 单元测试与 Widget 冒烟测试（含 sqflite_common_ffi）
├── docs/
│   └── DEVELOPMENT.md            # 详细架构设计、数据模型、API 适配与调试开发手册
├── GOOGLE_PLAY_RELEASE.md        # Google Play 商店上架与 .aab 打包指南
└── PRIVACY_POLICY.md             # 中英文隐私政策声明
```

---

## 本地开发环境配置

### 1. 环境要求
- **Flutter SDK：** `3.50.x` 或兼容版本（Dart SDK `^3.14.3`）
- **Android 构建：** JDK 17、Android SDK（`compileSdk 36`，`minSdk 24`）
- **iOS 构建：** macOS + Xcode 15+（Windows 下可通过 GitHub Actions `macos-latest` 自动构建 `.ipa`）

### 2. 安装依赖与运行测试

```powershell
flutter pub get
flutter analyze
flutter test
```

### 3. 配置 Android 本地正式签名

1. 复制 `android/key.properties.example` 为 `android/key.properties`（已被 `.gitignore` 忽略，严禁提交到 Git）：
   ```properties
   storePassword=<你的密钥库密码>
   keyPassword=<你的密钥密码>
   keyAlias=upload
   storeFile=D:/Keys/redmine-field-release.jks
   ```
2. 执行本地 Release 构建：
   ```powershell
   flutter build apk --release
   ```
   产物输出至 `build/app/outputs/flutter-apk/app-release.apk`。

---

## 构建与签名发布

### 触发 GitHub Release 自动发版

1. 更新 `pubspec.yaml` 中的版本号（例如 `version: 1.0.1+2`）并提交到 `main` 分支。
2. 创建并推送版本标签：
   ```powershell
   git tag -a v1.0.1 -m "Redmine Field v1.0.1"
   git push origin v1.0.1
   ```
3. GitHub Actions（`.github/workflows/release.yml`）将自动并行构建 Android 正式签名 `.apk` 与 iOS 无签名 `.ipa`，生成 `SHA256SUMS.txt` 并发布到 **Releases** 页面。

### iOS 端安装说明
- 无付费 Apple Developer 账号时，可在 Windows/Mac 上使用 **Sideloadly** 或 **AltStore** 导入 Release 中的 `redmine-field-v*-ios-unsigned.ipa`，使用个人 Apple ID 重签安装至 iPhone（每 7 天使用同一 Apple ID 覆盖重签即可保留全部本地数据）。

---

## CI/CD 自动化流水线与 Secrets 说明

GitHub 仓库需配置以下 **Actions Secrets** 以启用 Android 云端正式签名（未配置时自动回退为 Debug 签名）：

| Secret 名称 | 说明 |
| :--- | :--- |
| `ANDROID_KEYSTORE_BASE64` | 正式 `.jks` 密钥库文件的 Base64 编码内容 |
| `ANDROID_STORE_PASSWORD` | 密钥库密码（`storePassword`） |
| `ANDROID_KEY_PASSWORD` | 密钥密码（`keyPassword`） |
| `ANDROID_KEY_ALIAS` | 密钥别名（默认 `upload`） |

---

## 文档导航

- **[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)**：架构分层、SQLite 表结构、Redmine REST API 与非管理员 HTML 表单回退机制、测试规范及常见问题排查。
- **[GOOGLE_PLAY_RELEASE.md](GOOGLE_PLAY_RELEASE.md)**：Google Play Console 上架流程、`.aab` 构建与数据安全表单填报指南。
- **[PRIVACY_POLICY.md](PRIVACY_POLICY.md)**：中英文隐私政策与本地数据存储说明。
