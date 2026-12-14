# Redmine Field 开发手册 (Development Guide)

本文档面向参与 `redmine-field` 维护与二次开发的工程师，系统说明技术栈选型、分层架构、**Web (PWA) / Android / iOS 三端适配机制**、本地 SQLite 存储设计、Redmine 服务端适配策略、双模语音与图像处理管线以及测试规范。

---

## 1. 技术栈与核心依赖

| 领域 | 选型 | 版本约束 | 用途说明 |
| :--- | :--- | :--- | :--- |
| **UI 框架** | Flutter / Material 3 | Dart `^3.14.3` | 跨平台 UI 渲染，覆盖 Web (PWA)、Android 与 iOS |
| **状态管理** | `flutter_riverpod` | `^2.6.1` | 响应式状态管理、服务注入与测试环境覆写（`ProviderScope`） |
| **网络请求** | `dio` | `^5.7.0` | REST API 调用、二进制流上传下载、跨平台 HTTP 适配器与 Web 动态代理 |
| **本地数据库** | `sqflite` / `sqflite_common_ffi_web` / `sqflite_common_ffi` | `^2.4.1` / `^1.0.0` | 原生端 SQLite + Web 端 IndexedDB SQLite WASM 持久化存储 |
| **键值配置** | `shared_preferences` | `^2.3.5` | 语言偏好、水印开关、语音转写模式及 API 配置 |
| **图像采集与处理** | `image_picker`、`flutter_image_compress`、`image` | `^1.1.2` / `^2.3.0` / `^4.5.2` | 系统拍照/选图、EXIF 旋转校正、压图与标注合成 |
| **语音识别** | `speech_to_text`、`record` | `^7.0.0` / `^6.0.0` | 系统原生实时语音识别 + 云端 Whisper/Gemini 录音采集 |

---

## 2. 分层架构与跨平台隔离设计

项目采用单向依赖的四层架构（`UI -> Providers / Services -> Data -> Utils`），并通过 Dart 条件导入（`if (dart.library.html)`）隔离 Web 与原生端（Android/iOS）的底层差异，确保修改 Web 适配逻辑不影响移动原生端：

| 抽象能力 | 原生实现（Android / iOS） | Web (PWA) 实现 |
| :--- | :--- | :--- |
| **HTTP 底层适配器** | `lib/data/api/http_adapter_io.dart`（`IOHttpClientAdapter`，支持 `allowUnsafeSsl` 自签名证书放行） | `lib/data/api/http_adapter_web.dart`（空实现，由浏览器与 Nginx 代理处理 TLS） |
| **SQLite 数据库工厂** | `lib/data/local/db_factory_io.dart`（默认原生 `sqflite` 工厂） | `lib/data/local/db_factory_web.dart`（`databaseFactory = databaseFactoryFfiWeb`） |
| **本地文件存储** | `lib/services/local_file_store_io.dart`（磁盘文件系统读写） | `lib/services/local_file_store.dart` + `local_file_store_web.dart`（SQLite `local_blobs` 二进制存储 + Blob/Data URI 读取） |

```text
┌─────────────────────────────────────────────────────────────┐
│  UI Layer (lib/ui/screens/, lib/ui/widgets/, lib/l10n/)     │
│  页面交互、表单渲染、标注画布、多语言文案、响应式布局适配        │
└──────────────────────────────┬──────────────────────────────┘
                               │ ref.watch / ref.read
┌──────────────────────────────▼──────────────────────────────┐
│  State & Service Layer (lib/providers/, lib/services/)      │
│  - app_providers.dart      全局状态、当前服务器、同步触发器     │
│  - outbox_sync_service.dart 离线草稿上传与附件 token 断点续传  │
│  - local_file_store_*.dart  跨平台本地照片/附件读写封装        │
│  - photo_processor.dart     压图、EXIF 校正、标注与水印渲染    │
│  - voice_input_service.dart 本地 STT 与云端 Whisper/Gemini 调度│
└──────────────────────────────┬──────────────────────────────┘
                               │
┌──────────────────────────────▼──────────────────────────────┐
│  Data Layer (lib/data/api/, lib/data/local/, lib/data/models/)│
│  - redmine_api_client.dart  Redmine REST API + Web 代理路由   │
│  - app_database.dart        SQLite 建表、CRUD 与缓存隔离      │
│  - db_factory_*.dart        IO / Web 数据库工厂初始化         │
│  - redmine_models.dart      不可变模型与字段推断算法          │
│  - app_settings.dart        应用全局设置模型                  │
└──────────────────────────────┬──────────────────────────────┘
                               │
┌──────────────────────────────▼──────────────────────────────┐
│  Utils Layer (lib/utils/)                                   │
│  - redmine_form_schema_parser.dart  解析 /issues/new HTML 表单│
│  - redmine_validation_helper.dart   解析 HTTP 422 必填错误    │
│  - journal_formatter.dart           格式化 Issue 历史变更记录  │
└─────────────────────────────────────────────────────────────┘
```

---

## 3. 核心业务机制设计

### 3.1 多服务器路由与鉴权策略 (`RedmineApiClient`)
- 每个服务器配置（`ServerConnection`）支持两种鉴权方式：
  1. **API Key 模式**：在请求头附加 `X-Redmine-API-Key: <apiKey>`（推荐，免暴露登录密码）。
  2. **Basic Auth 模式**：生成 `Authorization: Basic <base64(username:password)>` 请求头。
- **Android / iOS 原生端（`!kIsWeb`）**：
  - 直接请求 `server.normalizedBaseUrl`。
  - 当开启 `allowUnsafeSsl = true` 时，通过自定义 `IOHttpClientAdapter` 放行自签名证书，适配企业内网自建 HTTPS 站点。
- **Web (PWA) 端（`kIsWeb`）**：
  - 若配置的 `baseUrl` 为外部站点（非当前站点 `Uri.base.origin` 且不包含 `/redmine-proxy`），客户端自动将 `Dio.options.baseUrl` 重写为 `<Uri.base.origin>/redmine-proxy`，同时注入请求头 `X-Redmine-Target: <server.normalizedBaseUrl>`。
  - Nginx 接收 `/redmine-proxy/<path>` 请求后，先按 `ALLOWED_REDMINE_HOSTS` 白名单校验目标主机，再根据 `X-Redmine-Target` 动态路由至对应 Redmine 服务器（支持带子路径的目标地址，如 `https://redmine.example.com/project`），从而在浏览器端无 CORS 报错地安全支持多台 Redmine 实例。

### 3.2 非管理员权限回退（HTML 表单 Schema 解析）
Redmine 默认仅允许管理员调用 `GET /custom_fields.json`；普通巡检人员调用该接口会收到 `HTTP 403`。为保证普通账号仍能正确渲染必填星号（`*`）和下拉列表选项，客户端采用三级降级策略：

1. **优先读取权威 REST 接口**：尝试请求 `/custom_fields.json`，成功则标记 `hasAuthoritativeCustomFields = true`。
2. **HTML 表单自动抓取（`redmine_form_schema_parser.dart`）**：当接口返回 `403` 时，客户端携带同一鉴权信息请求网页端 `GET /projects/<identifier>/issues/new`（新建）或 `GET /issues/<id>/edit`（编辑），解析 HTML `<form id="issue-form">` 中的 `<label>`（识别 `<span class="required">*</span>`）、`<select>` 选项列表及 `<input>` 类型，生成 `ProjectFormSchema` 并持久化到 SQLite（`form_schema::<serverId>::<projectId>::<trackerId>`）。
3. **运行时 `422` 错误学习（`redmine_validation_helper.dart`）**：若服务端仍返回 `HTTP 422`（如 `Unit 不能为空字符`），正则匹配缺失字段名并记录至 `learned_required::<serverId>::<projectId>::<trackerId>`，下次打开表单自动标记为必填。

### 3.3 附件自定义字段自动匹配 (`redmine_models.dart`)
现场巡检报告通常依赖固定的图片槽位字段，客户端通过字段格式与中英文关键词自动匹配：
- **整改前照片（`findAsFoundPictureField`）**：筛选 `field_format == "attachment"` 的字段，优先匹配名称包含 `as_found`、`before`、`整改前`、`缺失` 的字段，否则回退为第一个附件字段。
- **整改后照片（`findClosedPictureField`）**：优先匹配名称包含 `closed`、`as_left`、`after`、`rectif`、`整改后`、`整改完成` 的字段，否则取不同于整改前字段的第二个附件字段。
- 多拍的其余照片自动以常规 `uploads` 数组形式挂载为 Issue 普通附件。

### 3.4 离线草稿箱与断点续传 (`OutboxSyncService`)
- 当网络超时（`connectionTimeout` / `receiveTimeout`）或无连接（`connectionError`）时，用户可将新建或闭环表单存入 `outbox_drafts` 表（状态 `pending`）。
- 同步执行流程：
  1. 逐张遍历 `photoPaths`，调用 `POST /uploads.json?filename=...` 上传图片，每上传成功一张立即将返回的 `token` 写入 `uploaded_tokens_json` 并落盘。
  2. 若中途再次断网，下次重试时自动跳过已有 `token` 的照片，仅上传剩余照片。
  3. 全部附件就绪后组装 `custom_fields` 与 `uploads` 载荷，提交 `POST /issues.json`（新建）或 `PUT /issues/<id>.json`（闭环），成功后删除该草稿记录。

---

## 4. 本地 SQLite 数据库结构 (`lib/data/local/app_database.dart`)

数据库文件名为 `redmine_field.db`（当前 Schema `version: 2`，支持 `v1 -> v2` 自动无损迁移），在 Android/iOS 中落盘于应用私有 SQLite 目录，在 Web 端通过 `sqflite_common_ffi_web` 持久化至浏览器 IndexedDB（`sqflite_databases`），包含 6 张核心数据表：

| 表名 | 主键 | 存储内容 |
| :--- | :--- | :--- |
| `servers` | `id` (TEXT) | 服务器连接配置（名称、URL、鉴权类型、API Key/密码、自签名证书开关、默认标记、上次选中的项目 ID） |
| `metadata_cache` | `server_id` (TEXT) | 站点元数据快照（项目列表、跟踪、状态、优先级、自定义字段定义 JSON） |
| `issues_cache` | `cache_key` (TEXT) | 列表查询结果离线缓存 |
| `field_defaults` | `scope_key` (TEXT) | 复用了三种作用域键值：<br>• `<serverId>::<projectId>`：连续巡检记忆的默认字段值<br>• `learned_required::<serverId>::<projectId>::<trackerId>`：422 学习到的必填字段 ID<br>• `form_schema::<serverId>::<projectId>::<trackerId>`：HTML 解析得到的表单 Schema |
| `outbox_drafts` | `id` (TEXT) | 离线新建/闭环草稿（载荷 JSON、本地图片路径列表、已上传 `uploaded_tokens_json`、重试次数与错误信息） |
| `local_blobs` | `blob_key` (TEXT) | Web (PWA) 端现场压缩照片与草稿附件的原始二进制 `BLOB`（替代 `localStorage` 避免 5 MB 上限），提交/同步/删草稿后自动清理未引用项 |

---

## 5. 三端平台配置要点（Web / Android / iOS）

### Web (PWA + Nginx 动态代理)
- **动态多目标反向代理与安全加固（`nginx.conf` + `docker-entrypoint.sh`）：**
  - 启动脚本根据 `ALLOWED_REDMINE_HOSTS` 动态生成 `map $http_x_redmine_target $redmine_target_allowed` 白名单规则（留空时默认仅放行 `REDMINE_UPSTREAM` 主机，未授权目标返回 `403`）；未提供 `X-Redmine-Target` 时回退至 `REDMINE_UPSTREAM`。
  - 默认仅允许同源 PWA 访问（`CORS_ALLOWED_ORIGINS` 为空时不输出任意反射 `Access-Control-Allow-Origin` / `Credentials`）；必要时可配置逗号分隔的允许 Origin 列表。
  - 在 `location /redmine-proxy/` 中启用 `proxy_ssl_server_name on;`（确保 HTTPS SNI 虚拟主机正常握手）与 `proxy_ssl_verify off;`（兼容企业自签名证书），并由启动脚本自动写入 `/etc/resolv.conf` 的 DNS（兼容 IPv6 `[addr]` 格式）到 `resolver` 指令。
- **SQLite WASM SharedWorker 运行时：**
  - `web/sqflite_sw.js` 与 `web/sqlite3.wasm` 必须位于 Web 站点根目录（`flutter build web` 会自动将其复制到 `build/web/`）。
  - 若缺少 `sqflite_sw.js`，Nginx 的 SPA 兜底规则（`try_files $uri $uri/ /index.html`）会返回 HTML 内容，导致浏览器控制台报 `Uncaught SyntaxError: Unexpected token '<'` 与 `SqfliteFfiWebException()`，使保存服务器配置卡在「保存中...」。
  - 升级 `sqflite_common_ffi_web` 后可通过 `dart run sqflite_common_ffi_web:setup`（或在 Windows 下直接使用 `dart compile js -O2 -o web/sqflite_sw.js ...` + 下载对应版本 `sqlite3.wasm`）更新这两个文件。
- **静态产物纳入 Git：** `.gitignore` 已放行 `!/build/web/`，每次修改前端代码后重新执行 `flutter build web --release` 并随源码一起提交，VPS 直接 `git pull` + `docker compose build --no-cache && docker compose up -d --force-recreate` 即可上线。

### Android (`android/`)
- **包名与命名空间：** `android/app/build.gradle.kts` 中 `namespace` 与 `applicationId` 均为 `site.pigoc.redmineField`，主入口类位于 `android/app/src/main/kotlin/site/pigoc/redmineField/MainActivity.kt`。
- **权限合规：** 已移除宽泛的 `READ_MEDIA_IMAGES` 权限，仅保留 `INTERNET`、`CAMERA`、`RECORD_AUDIO`，相册选图在 Android 13+ 自动调用系统原生 Photo Picker。
- **明文传输：** `AndroidManifest.xml` 开启 `android:usesCleartextTraffic="true"` 以兼容局域网 `http://` Redmine 服务器（若上架 Google Play 且仅需公网 HTTPS，可按 `GOOGLE_PLAY_RELEASE.md` 关闭此项）。

### iOS (`ios/`)
- **Bundle Identifier：** `ios/Runner.xcodeproj/project.pbxproj` 中主目标为 `site.pigoc.redmineField`，测试目标为 `site.pigoc.redmineField.RunnerTests`。
- **隐私权限与 HTTP 支持（`ios/Runner/Info.plist`）：**
  - `NSCameraUsageDescription`（拍照）
  - `NSPhotoLibraryUsageDescription` / `NSPhotoLibraryAddUsageDescription`（选图与保存标注图）
  - `NSMicrophoneUsageDescription` / `NSSpeechRecognitionUsageDescription`（语音输入与转写）
  - `NSAppTransportSecurity -> NSAllowsArbitraryLoads = true`（支持内网 `http://` Redmine 站点）
- **桌面名称本地化：** 通过 `zh-Hans.lproj/InfoPlist.strings` 与 `en.lproj/InfoPlist.strings` 在中文系统显示为 **Redmine 现场巡检**，英文系统显示为 **Redmine Field**。

---

## 6. 测试与代码规范

### 运行静态检查与单元测试
```powershell
flutter analyze
flutter test
```

### 测试编写规范
- **内存数据库隔离：** Widget 测试（`test/widget_smoke_test.dart`）使用 `_InMemoryAppDatabase` 覆写 `appDatabaseProvider`，避免依赖原生平台 Channel；纯数据库逻辑测试可使用 `sqflite_common_ffi` 在桌面端运行真实 SQLite 引擎。
- **网络桩（Stub Adapter）：** 单元测试中通过 `RedmineApiClient(..., dioOverride: dio)` 注入自定义 `HttpClientAdapter` 模拟 Redmine JSON 响应、HTML 表单及 `422`/`403` 异常分支，禁止在单元测试中发起真实外部网络请求。
- **小屏溢出检查：** 新增页面或弹窗时，建议在测试中设置 `tester.view.physicalSize = const Size(360, 780)` 验证窄屏设备无 `RenderFlex overflow`。
