# Redmine 现场巡检移动端客户端 (Flutter · Android)

参考 OpenRedmine 多服务器架构与 Redmine REST API 设计，专为工程现场巡检打造：

## 核心功能

1. **多实例 & 动态字段（跨 Redmine 站点通用）**
   - 支持同时配置多个 Redmine 服务器（API Key 或账号密码 Basic Auth），支持自签名 HTTPS 证书开关。
   - 自动识别项目的自定义字段（`Unit`、`Sub Sys No.`、`Discipline`、`Contractor`、`Area` 等），并依据 `field_format == "attachment"` 自动匹配 `As-found picture` 与 `Closed picture`。
2. **现场发现问题极速录入**
   - 自动记忆上次巡检的项目/类型/优先级与自定义字段值，连续录入只需「拍照 → 语音说问题 → 提交」。
   - 支持照片自动压图（EXIF 校正 + ≤1600px JPEG）、**红笔圈画标注缺陷**（圆圈/方框/箭头/画笔）与**可开关中文工程水印**。
   - **双模语音转文字**：默认调用手机系统语音识别实时上屏；也可在设置中切换 Whisper 兼容接口或 Gemini API 录音转写。
3. **一键拍照闭环（`Closed picture`）**
   - 列表或详情页一键点击「拍照闭环」，默认将目标状态设为 **`Completed`（待验证）**（可切换为 `Closed` 或保持原状态），第 1 张照片绑定到 `Closed picture`，多拍的照片自动挂为普通附件。
4. **弱网离线草稿箱（Offline Outbox）**
   - 无网络或请求超时时可先存为离线草稿，恢复信号后在「离线草稿箱」一键批量同步；已成功上传的照片自动缓存 `token`，断网重试不重复传图。

## 本地构建命令

```powershell
cd flutter-app
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

产物位于：`build/app/outputs/flutter-apk/app-release.apk`。
