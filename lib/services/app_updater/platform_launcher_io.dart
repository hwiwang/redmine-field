import 'dart:io';

import 'package:flutter/services.dart';

import 'platform_launcher.dart';

const MethodChannel _updaterChannel = MethodChannel(
  'site.pigoc.redmineField/app_updater',
);

PlatformLauncher createPlatformLauncher() => _IoPlatformLauncher();

class _IoPlatformLauncher implements PlatformLauncher {
  @override
  bool get isAndroid => Platform.isAndroid;

  @override
  bool get isIOS => Platform.isIOS;

  @override
  bool get isWeb => false;

  @override
  Future<bool> openUrl(String url) async {
    try {
      final result = await _updaterChannel.invokeMethod<bool>('openUrl', {
        'url': url,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> canRequestPackageInstalls() async {
    if (!isAndroid) return false;
    try {
      final result = await _updaterChannel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openInstallPermissionSettings() async {
    if (!isAndroid) return false;
    try {
      final result = await _updaterChannel.invokeMethod<bool>(
        'openInstallPermissionSettings',
      );
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> installApk(String filePath) async {
    if (!isAndroid) return false;
    try {
      final result = await _updaterChannel.invokeMethod<bool>('installApk', {
        'filePath': filePath,
      });
      return result ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
