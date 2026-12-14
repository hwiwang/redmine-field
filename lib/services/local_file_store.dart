import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../data/local/app_database.dart';
import 'local_file_store_io.dart'
    if (dart.library.html) 'local_file_store_web.dart' as platform_store;

/// Cross-platform local binary storage for compressed photos & temporary audio.
///
/// - On Android/iOS/Desktop: stores files under `<AppDocs>/photos/` and returns
///   native filesystem paths.
/// - On Flutter Web / PWA: stores raw binary BLOBs in SQLite (`local_blobs`
///   table backed by IndexedDB via `sqflite_common_ffi_web`) under
///   `web_blob://<id>` keys, with transparent legacy fallback read/delete from
///   `SharedPreferences` for blobs created prior to v2.
class LocalFileStore {
  static const _uuid = Uuid();
  static const String webScheme = 'web_blob://';
  static AppDatabase? _blobDb;

  static void configureBlobDatabase(AppDatabase db) {
    _blobDb = db;
  }

  static AppDatabase _resolveBlobDb() => _blobDb ??= AppDatabase();

  static bool isVirtualWebPath(String path) => path.startsWith(webScheme);

  static String _newVirtualPath(String prefix, String ext) =>
      '$webScheme${prefix}_${_uuid.v4()}$ext';

  static Future<String> saveVirtualBlob(
    Uint8List bytes, {
    String prefix = 'photo',
    String extension = '.jpg',
  }) async {
    final ext = extension.startsWith('.') ? extension : '.$extension';
    final virtualPath = _newVirtualPath(prefix, ext);
    await _resolveBlobDb().saveBlob(virtualPath, bytes);
    return virtualPath;
  }

  static Future<String> saveBytes(
    Uint8List bytes, {
    String prefix = 'photo',
    String extension = '.jpg',
    bool temporary = false,
  }) async {
    final ext = extension.startsWith('.') ? extension : '.$extension';
    if (kIsWeb) {
      return saveVirtualBlob(bytes, prefix: prefix, extension: ext);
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
    if (isVirtualWebPath(path)) {
      final dbBytes = await _resolveBlobDb().loadBlob(path);
      if (dbBytes != null) {
        return dbBytes;
      }
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        final b64 = prefs.getString(path);
        if (b64 != null && b64.isNotEmpty) {
          return base64Decode(b64);
        }
      }
      throw Exception('Web cached blob not found: $path');
    }
    if (kIsWeb) {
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
    if (isVirtualWebPath(path)) {
      if (await _resolveBlobDb().blobExists(path)) {
        return true;
      }
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        return prefs.containsKey(path);
      }
      return false;
    }
    if (kIsWeb) {
      return path.startsWith('blob:') || path.startsWith('data:');
    }
    return platform_store.fileExists(path);
  }

  static Future<void> delete(String path) async {
    if (path.trim().isEmpty) return;
    if (isVirtualWebPath(path)) {
      await _resolveBlobDb().deleteBlob(path);
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.containsKey(path)) {
          await prefs.remove(path);
        }
      }
      return;
    }
    if (kIsWeb) {
      return;
    }
    await platform_store.deleteFile(path);
  }

  static Future<void> deleteAll(Iterable<String> paths) async {
    for (final path in paths) {
      if (path.trim().isEmpty) continue;
      try {
        await delete(path);
      } catch (_) {
        // Best-effort cleanup; never fail a completed submission or sync.
      }
    }
  }
}
