import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'local_file_store_io.dart'
    if (dart.library.html) 'local_file_store_web.dart' as platform_store;

/// Cross-platform local binary storage for compressed photos & temporary audio.
///
/// - On Android/iOS/Desktop: stores files under `<AppDocs>/photos/` and returns
///   native filesystem paths.
/// - On Flutter Web / PWA: stores Base64 blobs in `SharedPreferences` under
///   `web_blob://<id>` keys (and reads `blob:` / `data:` URLs returned by
///   `image_picker` / `record` via XHR/Fetch).
class LocalFileStore {
  static const _uuid = Uuid();
  static const String webScheme = 'web_blob://';

  static bool isVirtualWebPath(String path) => path.startsWith(webScheme);

  static String _newVirtualPath(String prefix, String ext) =>
      '$webScheme${prefix}_${_uuid.v4()}$ext';

  static Future<String> saveBytes(
    Uint8List bytes, {
    String prefix = 'photo',
    String extension = '.jpg',
    bool temporary = false,
  }) async {
    final ext = extension.startsWith('.') ? extension : '.$extension';
    if (kIsWeb) {
      final virtualPath = _newVirtualPath(prefix, ext);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(virtualPath, base64Encode(bytes));
      return virtualPath;
    }

    final baseDir = temporary
        ? await getTemporaryDirectory()
        : await getApplicationDocumentsDirectory();
    final subDirName = temporary ? 'voice_tmp' : 'photos';
    final filePath =
        p.join(baseDir.path, subDirName, '${prefix}_${_uuid.v4()}$ext');
    await platform_store.writeFileBytes(filePath, bytes);
    return filePath;
  }

  static Future<Uint8List> readBytes(String path) async {
    if (kIsWeb) {
      if (isVirtualWebPath(path)) {
        final prefs = await SharedPreferences.getInstance();
        final b64 = prefs.getString(path);
        if (b64 == null || b64.isEmpty) {
          throw Exception('Web cached blob not found: $path');
        }
        return base64Decode(b64);
      }
      if (path.startsWith('data:')) {
        final comma = path.indexOf(',');
        if (comma > 0) {
          return base64Decode(path.substring(comma + 1));
        }
      }
      return platform_store.readWebUriBytes(path);
    }
    return platform_store.readFileBytes(path);
  }

  static Future<bool> exists(String path) async {
    if (path.trim().isEmpty) return false;
    if (kIsWeb) {
      if (isVirtualWebPath(path)) {
        final prefs = await SharedPreferences.getInstance();
        return prefs.containsKey(path);
      }
      return path.startsWith('blob:') || path.startsWith('data:');
    }
    return platform_store.fileExists(path);
  }

  static Future<void> delete(String path) async {
    if (path.trim().isEmpty) return;
    if (kIsWeb) {
      if (isVirtualWebPath(path)) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(path);
      }
      return;
    }
    await platform_store.deleteFile(path);
  }
}
