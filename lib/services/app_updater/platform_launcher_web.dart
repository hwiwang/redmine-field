import 'package:web/web.dart' as web;

import 'platform_launcher.dart';

PlatformLauncher createPlatformLauncher() => _WebPlatformLauncher();

class _WebPlatformLauncher implements PlatformLauncher {
  @override
  bool get isAndroid => false;

  @override
  bool get isIOS => false;

  @override
  bool get isWeb => true;

  @override
  Future<bool> openUrl(String url) async {
    try {
      web.window.open(url, '_blank', 'noopener,noreferrer');
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> canRequestPackageInstalls() async => false;

  @override
  Future<bool> openInstallPermissionSettings() async => false;

  @override
  Future<bool> installApk(String filePath) async => false;
}
