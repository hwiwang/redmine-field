# Privacy Policy · Redmine 现场巡检 (Redmine Field)

**Last Updated / 更新日期**：2026-12-11

---

## 中文声明

「Redmine 现场巡检」（以下简称“本应用”）是一款纯客户端工具，用于协助工程及现场人员将检查照片、问题描述与整改闭环信息直接提交至用户自行管理的 Redmine 服务器。开发者不运营后端中转服务器，也不收集、存储或出售用户的任何个人数据。

### 1. 我们处理的本地数据与用途
- **服务器连接配置与凭据**：您输入的 Redmine 地址、个人 API Key 或用户名密码仅存储在设备本地私有 SQLite 数据库中，仅用于向您指定的 Redmine 服务器发起认证请求。
- **相机与照片**：仅在您主动点击拍照或从系统照片选择器选图时读取图片，用于本地压缩、缺陷标注、可选水印叠加及上传至您指定的 Redmine 服务器。Android 13 及以上系统采用原生 Photo Picker 选图，不申请相册全量读取权限。
- **麦克风与语音**：仅在您主动点击语音录入按钮时启用麦克风。若使用系统语音识别，语音由设备系统识别服务处理；若您主动在设置中开启“云端转写 API”，录音文件将直传至您自行配置的语音识别接口（如 Whisper 兼容接口或 Google Gemini API）。
- **离线草稿缓存**：弱网下保存的草稿和待上传照片暂存在应用私有沙盒目录中，同步完成后自动清理草稿记录。

### 2. 数据共享与第三方服务
- 除您主动配置的 Redmine 服务器及（可选）云端语音转写服务外，本应用不会向任何第三方或开发者服务器发送任何数据，也不集成第三方广告或统计 SDK。

### 3. 数据删除与权限控制
- 您可在应用内随时删除已保存的服务器记录与离线草稿，或在系统设置中撤销相机/麦克风权限、清除应用数据以彻底删除全部本地数据。

---

## English Privacy Policy

**Redmine Field** ("the App") is a direct client utility that connects solely to user-configured Redmine servers. The developer does not operate any relay backend and does not collect, store, track, or sell your personal or operational data.

### 1. Data Handled Locally on Your Device
- **Server Credentials**: Server URLs, personal API keys, or Basic Auth credentials are stored locally in the app's private SQLite database and sent only to the Redmine host you specify.
- **Camera & Photos**: Accessed only when you take a field photo or choose an image via the system Photo Picker (`image_picker`) for compression, annotation, optional watermarking, and upload to your Redmine server. On Android 13+, the App does not request broad `READ_MEDIA_IMAGES` storage access.
- **Microphone & Speech Input**: Accessed only when you tap the voice input button. Depending on your setting, audio is processed either by the device's on-device/system speech recognition service or sent directly to the Cloud ASR endpoint (e.g., Whisper-compatible API or Gemini API) that you configure.
- **Offline Drafts**: Pending issue drafts and compressed images remain in private app storage until synced or deleted.

### 2. Data Sharing & Third Parties
- Data is transmitted exclusively to the Redmine server (and optional Cloud ASR provider) configured by the user. The App contains no third-party advertising, analytics, or telemetry SDKs.

### 3. User Control & Data Deletion
- You can delete saved servers, cached drafts, or revoke Camera/Microphone permissions at any time in the App or Android system settings, or uninstall the App to remove all local data.
