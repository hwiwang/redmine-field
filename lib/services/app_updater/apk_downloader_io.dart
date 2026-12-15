import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

Future<String> prepareUpdateCacheDir(
  Future<String> Function()? tempDirPathProvider,
) async {
  final basePath = tempDirPathProvider != null
      ? await tempDirPathProvider()
      : (await getTemporaryDirectory()).path;
  final updatesDir = Directory(p.join(basePath, 'updates'));
  if (!await updatesDir.exists()) {
    await updatesDir.create(recursive: true);
  }
  await for (final entity in updatesDir.list()) {
    if (entity is File) {
      final lower = entity.path.toLowerCase();
      if (lower.endsWith('.apk') || lower.endsWith('.part')) {
        try {
          await entity.delete();
        } catch (_) {}
      }
    }
  }
  return updatesDir.path;
}

Future<bool> verifyZipMagicBytes(String filePath) async {
  final file = File(filePath);
  if (!await file.exists()) return false;
  final raf = await file.open();
  try {
    final header = await raf.read(4);
    return header.length == 4 &&
        header[0] == 0x50 &&
        header[1] == 0x4B &&
        header[2] == 0x03 &&
        header[3] == 0x04;
  } finally {
    await raf.close();
  }
}

Future<int> readFileLength(String filePath) => File(filePath).length();

Future<String> computeFileSha256(String filePath) async {
  final digest = await sha256.bind(File(filePath).openRead()).first;
  return digest.toString().toLowerCase();
}

Future<void> renameTempFile(String partPath, String finalPath) async {
  final target = File(finalPath);
  if (await target.exists()) {
    await target.delete();
  }
  await File(partPath).rename(finalPath);
}

Future<void> deleteFileIfExists(String filePath) async {
  final file = File(filePath);
  if (await file.exists()) {
    try {
      await file.delete();
    } catch (_) {}
  }
}

Future<int?> downloadToFile({
  required Dio dio,
  required String url,
  required String savePath,
  CancelToken? cancelToken,
  void Function(int received, int total)? onProgress,
}) async {
  final response = await dio.download(
    url,
    savePath,
    cancelToken: cancelToken,
    deleteOnError: true,
    onReceiveProgress: onProgress,
    options: Options(
      headers: const {'Cache-Control': 'no-cache'},
      receiveTimeout: const Duration(minutes: 5),
      sendTimeout: const Duration(seconds: 20),
    ),
  );
  final rawLength = response.headers.value(Headers.contentLengthHeader);
  return rawLength == null ? null : int.tryParse(rawLength.trim());
}
