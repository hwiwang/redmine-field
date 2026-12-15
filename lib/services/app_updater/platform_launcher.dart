import 'platform_launcher_io.dart'
    if (dart.library.js_interop) 'platform_launcher_web.dart' as impl;

abstract class PlatformLauncher {
  bool get isAndroid;
  bool get isIOS;
  bool get isWeb;

  Future<bool> openUrl(String url);
  Future<bool> canRequestPackageInstalls();
  Future<bool> openInstallPermissionSettings();
  Future<bool> installApk(String filePath);
}

PlatformLauncher createDefaultPlatformLauncher() =>
    impl.createPlatformLauncher();
