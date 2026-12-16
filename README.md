# Redmine 现场巡检客户端 (Redmine Field · Web / Android / iOS)

专为工程现场巡检、质量与安全尾项（Punch List）排查打造的跨平台客户端，支持 **Web (PWA) / Android / iOS** 三种模式运行。直接连接自建 Redmine 服务器，支持多服务器动态切换、动态自定义字段解析、HTML 表单权限回退、现场拍照标注、双模语音录入与弱网离线草稿箱。

- **统一应用标识（Application ID / Bundle ID）：** `site.pigoc.redmineField`
- **桌面显示名称：** `Redmine 现场巡检`（简体中文）/ `Redmine Field`（English）
- **安装包下载：** 前往本仓库 **Releases** 页面获取最新正式签名 Android `.apk` 与 iOS `.ipa`；Web (PWA) 静态构建产物（`build/web`）已随仓库同步，可直接通过 Docker + Nginx 部署。

---

## 目录

- [核心特性](#核心特性)
- [三种模式对比与使用指南（Web / Android / iOS）](#三种模式对比与使用指南web--android--ios)
- [目录结构与代码架构](#目录结构与代码架构)
- [本地开发环境配置](#本地开发环境配置)
- [构建与签名发布](#构建与签名发布)
- [CI/CD 自动化流水线与 Secrets 说明](#cicd-自动化流水线与-secrets-说明)
- [文档导航](#文档导航)

---

## 核心特性

1. **三端统一（Web PWA / Android / iOS）**
   - **Web (PWA)**：支持 PC 与手机浏览器直接打开或添加到主屏幕，内置 Nginx 动态反向代理（`X-Redmine-Target`）绕过浏览器 CORS 限制，支持基于 IndexedDB + SQLite WASM（`sqflite_sw.js` + `sqlite3.wasm`）的本地持久化存储。
   - **Android & iOS**：原生直连 Redmine 服务器，完整支持系统相机、相册、离线 SQLite 存储与后台自签名证书放行，与 Web 端互不干扰。
2. **多实例与双模式认证**
   - 支持同时管理并一键切换多台不同的 Redmine 服务器（含子路径站点，如 `https://redmine.example.com/project`）。
   - 支持 **API Key** 与 **账号密码（Basic Auth）** 登录；原生端支持局域网 `http://` 明文及自签名 HTTPS 证书开关。
3. **动态表单与非管理员权限兼容**
   - 自动按项目与跟踪（Tracker）过滤自定义字段，依据 `field_format == "attachment"` 自动绑定 `As-found picture`（整改前照片）与 `Closed picture`（整改后照片）。
   - 针对普通非管理员账号调用 `/custom_fields.json` 返回 `403` 的场景，自动抓取并解析网页端 `/projects/<id>/issues/new` 与 `/issues/<id>/edit` HTML 表单结构，恢复必填标记与下拉选项列表。
   - 捕获 HTTP `422` 校验失败响应，提取缺失字段并本地记忆为该项目/跟踪的必填项。
4. **现场拍照、红笔标注与工程水印**
   - 自动执行 EXIF 方向校正与 JPEG 压缩（默认最大边长 1600px），内置矩形、圆圈、箭头、自由画笔缺陷标注工具及可开关中文工程时间戳水印。
5. **双模语音转文字录入**
   - 支持设备端系统语音识别实时上屏，也支持在设置中配置 **OpenAI Whisper 兼容接口**（如硅基流动）或 **Google Gemini API** 进行高精度工程术语转写。
6. **一键拍照闭环与离线草稿箱（Offline Outbox）**
   - 列表与详情页支持一键「拍照闭环」，默认切换状态为 `Completed`（待验证）并绑定整改后照片。
   - 弱网或离线时可保存新建/闭环草稿至本地 SQLite，恢复网络后批量同步；已上传图片缓存 `upload token`，重试不重复上传。
7. **多语言界面**
   - 支持简体中文、繁體中文、English 实时切换（`lib/l10n/app_localizations.dart`）。

---

## 三种模式对比与使用指南（Web / Android / iOS）

| 维度 | Web (PWA) 模式 | Android 模式 | iOS 模式 |
| :--- | :--- | :--- | :--- |
| **分发方式** | Docker + Nginx 自托管（GitHub Actions 自动构建并推送至 GHCR） | GitHub Releases 正式签名 `.apk` | GitHub Releases 无签名 `.ipa`（Sideloadly / AltStore 重签） |
| **网络请求方式** | 自动路由至同源 `/redmine-proxy/` 并注入 `X-Redmine-Target` 请求头，支持多台不同 Redmine 动态转发 | `IOHttpClientAdapter` 直连目标 Redmine | `IOHttpClientAdapter` 直连目标 Redmine |
| **自签名证书 / 内网 HTTP** | 由 Nginx 反向代理侧处理（`proxy_ssl_verify off;`） | 应用内开关控制 + `usesCleartextTraffic` | 应用内开关控制 + `NSAllowsArbitraryLoads` |
| **本地数据库** | `sqflite_common_ffi_web`（IndexedDB + `sqflite_sw.js` + `sqlite3.wasm`） | 原生 `sqflite`（SQLite） | 原生 `sqflite`（SQLite） |

### 1. Web (PWA) 模式部署与使用

Web 静态产物由 GitHub Actions（`.github/workflows/publish-web-docker.yml`）自动编译并打包为多架构 Docker 镜像（`linux/amd64` / `linux/arm64`）推送至 `ghcr.io/hwiwang/redmine-field:latest`，服务端无需安装 Flutter SDK 或本地构建。

1. **在 VPS / Docker 主机拉取镜像并启动容器（公网部署必须配置目标白名单）：**
   ```bash
   git clone <仓库地址> /opt/redmine-field
   cd /opt/redmine-field
   # 从模板复制 .env（已被 .gitignore 忽略）并按实际环境修改
   cp .env.example .env
   nano .env
   docker compose pull
   docker compose up -d
   docker logs --tail 20 redmine-field-pwa
   ```
   `.env` 配置示例（仅填写主机名，不要带 `https://` 或子路径）：
   ```dotenv
   REDMINE_UPSTREAM=https://redmine.example.com
   ALLOWED_REDMINE_HOSTS=redmine.example.com,pmma.example.com
   CORS_ALLOWED_ORIGINS=
   ```
   > **安全与代理说明（公网 VPS）：**
   > - `ALLOWED_REDMINE_HOSTS` 留空时，容器默认**仅放行 `REDMINE_UPSTREAM` 所在主机**，访问其他未授权目标会返回 `HTTP 403`，防止成为开放代理 / SSRF 跳板。
   > - 如需连接多台 Redmine，将各台服务器域名（或通配符 `*.corp.com`、`host:port`）用英文逗号填入 `ALLOWED_REDMINE_HOSTS` 后执行 `docker compose up -d --force-recreate` 生效；校验仅匹配主机名，会自动放行该主机下的任意子路径（如 `/pmma`、`/shssbr`）。启动日志打印 `[redmine-field] ALLOWED_REDMINE_HOSTS=...` 即表示生效。
   > - 仅限纯内网可信环境时，才可将 `ALLOWED_REDMINE_HOSTS=*` 放行全部目标。
   > - `CORS_ALLOWED_ORIGINS` 默认留空（仅同源 PWA 访问），避免向任意第三方站点反射带凭证的 CORS 头。
   > - `nginx.conf` 已配置 `proxy_redirect $target_base/ /redmine-proxy/;`，可将上游返回的 `302 Location`（如非管理员账号探测 HTML 表单 `/issues/new` 触发跳转至 `/login`）重写为同源 `/redmine-proxy/`，避免浏览器跳出代理触发跨域 CORS 报错。

   后续更新只需执行：
   ```bash
   cd /opt/redmine-field
   docker compose pull
   docker compose up -d --force-recreate
   ```
2. **多台 Redmine 服务器配置方法：**
   - 在浏览器打开部署好的 PWA 地址（例如 `https://your-domain/`），点击「新增 Redmine 服务器」。
   - **Redmine 地址 (URL)** 直接填写目标 Redmine 的真实地址（如 `https://redmine.example.com/project`），**无需**手动填写 `/redmine-proxy`。
   - Web 客户端会自动将外部目标请求发往同源 `/redmine-proxy/` 并附带 `X-Redmine-Target` 请求头，由 Nginx 动态转发至对应的 Redmine 服务器。
3. **浏览器缓存刷新提示：**
   - 若升级版本后浏览器仍命中旧版静态资源，可在 DevTools（`F12`）→ **Application → Service Workers** 点击 **Unregister** 并清除站点存储后强制刷新页面。

### 2. Android 模式安装与升级

- 前往 **Releases** 页面下载最新正式签名包 `redmine-field-v*-android.apk`（支持 Android 7.0+）。
- 直接在手机端安装；后续新版本使用同一签名证书，可直接覆盖安装并保留本地服务器配置与离线草稿。

### 3. iOS 模式安装与重签

- 前往 **Releases** 页面下载最新无签名包 `redmine-field-v*-ios-unsigned.ipa`（支持 iOS 15.0+）。
- 无付费 Apple Developer 账号时，可在 Windows / macOS 上使用 **Sideloadly** 或 **AltStore** 导入 `.ipa`，使用个人 Apple ID 重签安装至 iPhone：
  1. 首次安装后在 iPhone「设置 → 通用 → VPN 与设备管理」中信任开发者证书；
  2. 在「设置 → 隐私与安全性」中开启「开发者模式」；
  3. 免费 Apple ID 证书有效期为 7 天，到期前使用同一 Apple ID 覆盖重签即可保留全部本地数据。

---

## 目录结构与代码架构

```text
redmine-field/
├── .github/workflows/
│   ├── build-android-apk.yml     # Push 自动构建正式签名 Android APK
│   ├── build-ios-ipa.yml         # 手动构建无签名 iOS IPA
│   ├── publish-web-docker.yml    # Push/Tag 自动编译 Flutter Web 并推送多架构镜像到 GHCR
│   └── release.yml               # 推送 v* 标签自动双端打包并发布 GitHub Release
├── android/                      # Android 原生工程配置（Kotlin / Gradle KTS）
│   ├── app/build.gradle.kts      # applicationId = "site.pigoc.redmineField"
│   └── key.properties.example    # 本地正式签名配置模板
├── ios/                          # iOS 原生工程配置（Swift / Xcode）
│   └── Runner/
│       ├── Info.plist            # 相机/相册/麦克风/语音权限与 NSAppTransportSecurity
│       ├── en.lproj/             # 英文应用名称本地化
│       └── zh-Hans.lproj/        # 简体中文应用名称本地化（Redmine 现场巡检）
├── web/                          # Flutter Web 模板与 SQLite WASM 运行时
│   ├── index.html                # Web 入口页
│   ├── manifest.json             # PWA 清单
│   ├── sqflite_sw.js             # sqflite_common_ffi_web SharedWorker 脚本
│   └── sqlite3.wasm              # SQLite WebAssembly 二进制
├── .dockerignore                 # 精简 Docker 构建上下文（仅包含 build/web、nginx.conf 与启动脚本）
├── .env.example                  # Docker 部署环境变量模板（复制为 .env 使用，.env 已被 Git 忽略）
├── Dockerfile                    # 基于 nginx:1.27-alpine 的 PWA 镜像定义
├── docker-entrypoint.sh          # 动态渲染 Nginx 白名单、CORS 与 DNS 配置的启动脚本
├── docker-compose.yml            # PWA 容器编排配置（默认映射 8088:80）
├── nginx.conf                    # PWA 静态托管 + X-Redmine-Target 白名单动态反代、TLS SNI 与 302 重定向重写
├── lib/
│   ├── main.dart                 # 应用入口与跨平台数据库工厂初始化
│   ├── data/
│   │   ├── api/                  # RedmineApiClient（Web 动态代理 / 原生直连适配器）
│   │   ├── local/                # AppDatabase 与跨平台 db_factory（IO / Web）
│   │   └── models/               # 领域模型（ServerConnection、RedmineIssue、OutboxDraft）
│   ├── l10n/                     # 三语本地化文案（zh-Hans / zh-Hant / en）
│   ├── providers/                # Riverpod 状态管理与依赖注入
│   ├── services/                 # 离线同步队列、跨平台文件存储、图片处理、双模语音识别
│   ├── ui/
│   │   ├── screens/              # 服务器管理、我的任务、问题列表/详情/新建/编辑/闭环、草稿箱、设置
│   │   └── widgets/              # 鉴权图片组件、本地图片组件、可搜索选择器、语音输入框
│   └── utils/                    # 历史记录格式化、HTML 表单解析器、422 校验提取器
├── test/                         # 单元测试与 Widget 冒烟测试（含 sqflite_common_ffi）
├── docs/
│   └── DEVELOPMENT.md            # 详细架构设计、三端适配、数据模型与调试开发手册
├── GOOGLE_PLAY_RELEASE.md        # Google Play 商店上架与 .aab 打包指南
└── PRIVACY_POLICY.md             # 中英文隐私政策声明
```

---

## 本地开发环境配置

### 1. 环境要求
- **Flutter SDK：** `3.50.x` 或兼容版本（Dart SDK `^3.14.3`）
- **Web 构建：** Flutter Web 工具链 + Docker（可选，用于本地验证 Nginx 反向代理）
- **Android 构建：** JDK 17、Android SDK（`compileSdk 36`，`minSdk 24`）
- **iOS 构建：** macOS + Xcode 15+（Windows 下可通过 GitHub Actions `macos-latest` 自动构建 `.ipa`）

### 2. 安装依赖与运行测试

```powershell
flutter pub get
flutter analyze
flutter test
```

### 3. 本地构建三种平台产物

- **构建 Web (PWA)：**
  ```powershell
  flutter build web --release
  ```
  构建产物输出至 `build/web/`（会自动包含 `web/sqflite_sw.js` 与 `web/sqlite3.wasm`），提交并推送至 GitHub 后 VPS 可直接拉取部署。
- **构建 Android 正式签名 APK：**
  1. 复制 `android/key.properties.example` 为 `android/key.properties`（已被 `.gitignore` 忽略，严禁提交到 Git）：
     ```properties
     storePassword=<你的密钥库密码>
     keyPassword=<你的密钥密码>
     keyAlias=upload
     storeFile=D:/Keys/redmine-field-release.jks
     ```
  2. 执行 Release 构建：
     ```powershell
     flutter build apk --release
     ```
     产物输出至 `build/app/outputs/flutter-apk/app-release.apk`。
- **构建 iOS 无签名 IPA（macOS）：**
  ```bash
  flutter build ios --release --no-codesign
  ```

---

## 构建与签名发布

### 触发 GitHub Release 自动发版

1. 更新 `pubspec.yaml` 中的版本号（例如 `version: 1.1.0+2`），若涉及前端改动则重新执行 `flutter build web --release` 并提交到 `main` 分支。
2. 创建并推送版本标签：
   ```powershell
   git tag -a v1.1.0 -m "Redmine Field v1.1.0"
   git push origin v1.1.0
   ```
3. GitHub Actions（`.github/workflows/release.yml`）将自动并行构建 Android 正式签名 `.apk` 与 iOS 无签名 `.ipa`，生成 `SHA256SUMS.txt` 并发布到 **Releases** 页面。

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

- **[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)**：架构分层、Web/Android/iOS 三端适配细节、SQLite 表结构、Redmine REST API 与非管理员 HTML 表单回退机制、测试规范及常见问题排查。
- **[GOOGLE_PLAY_RELEASE.md](GOOGLE_PLAY_RELEASE.md)**：Google Play Console 上架流程、`.aab` 构建与数据安全表单填报指南。
- **[PRIVACY_POLICY.md](PRIVACY_POLICY.md)**：中英文隐私政策与本地数据存储说明。
