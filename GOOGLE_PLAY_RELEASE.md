# Google Play 上架发布指南（Redmine Field）

本应用已完成基础合规与打包适配（移除 `READ_MEDIA_IMAGES`、对齐 `targetSdk = flutter.targetSdkVersion`、内置通用脱敏引导页与隐私声明、支持 `android/key.properties` 正式签名）。按以下步骤即可提交 Google Play：

---

## 1. 账号与发布通道选择
1. **个人 Google Play Console 账号**（一次性注册费 \$25）：
   - Google 规定新创建的个人账号应用上架正式版前，必须先在「封闭测试（Closed testing）」中邀请 **至少 12 名测试人员连续参与 14 天测试**，之后才可申请「正式发布」。
2. **企业/组织账号**（需申请 D-U-N-S 编码）：
   - 可直接发布正式版（无 12 人 / 14 天强制要求），也可通过 **Managed Google Play** 仅向企业内部设备私密分发。

---

## 2. 生成正式上传签名密钥并配置 `key.properties`
1. 在**工程目录外**生成上传密钥库（务必自行备份密钥文件与密码，丢失将无法更新已上架应用）：
   ```powershell
   D:\DevTools\jdk-17\bin\keytool.exe -genkey -v -keystore D:\Keys\redmine-upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. 复制 [android/key.properties.example](android/key.properties.example) 为 `android/key.properties`（已在 `.gitignore` 忽略，切勿提交到仓库），填入真实密码与路径：
   ```properties
   storePassword=你的密钥库密码
   keyPassword=你的密钥密码
   keyAlias=upload
   storeFile=D:/Keys/redmine-upload-keystore.jks
   ```
3. **可选（若公司外公开发行）**：
   - 修改 `android/app/build.gradle.kts` 中的 `applicationId` 与 `AndroidManifest.xml` / `MainActivity.kt` 包名为个人或开源域名（上架后 `applicationId` 永久不可更改）。
   - 如仅面向公网 HTTPS Redmine 用户，建议移除 `AndroidManifest.xml` 中的 `android:usesCleartextTraffic="true"` 并收紧 `allowUnsafeSsl` 选项，避免 Play 安全扫描给出高危警告。

---

## 3. 构建 Google Play 发布包（`.aab`）
Google Play 仅接受 Android App Bundle（`.aab`）：
```powershell
flutter pub get
flutter build appbundle --release
```
生成路径：`build/app/outputs/bundle/release/app-release.aab`。每次发布新版本前请递增 `pubspec.yaml` 中的 `version: 1.0.0+1`（例如 `1.0.1+2`）。

---

## 4. 商店物料、隐私政策与数据安全表单
1. **托管隐私政策 URL**：将 [PRIVACY_POLICY.md](PRIVACY_POLICY.md) 发布至公开网页（例如 GitHub Pages 或公司官网静态页面），在 Play Console「应用内容 → 隐私权政策」填入 URL。
2. **数据安全（Data Safety）申报要点**：
   - 开发者不收集任何数据（若将直连用户自建服务器判定为应用功能必需传输，请在表单中按“仅端到端传输至用户自建目标、不与第三方共享、仅客户端临时处理”如实勾选）。
   - 权限用途说明：`CAMERA`（现场缺陷/整改拍照）、`RECORD_AUDIO`（现场语音转文字录入）。
3. **视觉素材与图标**：
   - 应用已完成自定义启动图标替换，512×512 PNG 商店图标已生成至 `assets/icon/app_icon_512.png`（如需更换，替换母图后重新运行 `flutter_launcher_icons` 即可）。
   - 准备其余商店物料：**1024×500 PNG 置顶大图**、至少 **2 张手机端截图**（推荐同时覆盖英文/简体中文商店详情）。
