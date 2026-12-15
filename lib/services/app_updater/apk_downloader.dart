import 'package:dio/dio.dart';

import 'apk_downloader_io.dart'
    if (dart.library.js_interop) 'apk_downloader_web.dart' as impl;

Future<String> prepareUpdateCacheDir(
  Future<String> Function()? tempDirPathProvider,
) => impl.prepareUpdateCacheDir(tempDirPathProvider);

Future<bool> verifyZipMagicBytes(String filePath) =>
    impl.verifyZipMagicBytes(filePath);

Future<int> readFileLength(String filePath) => impl.readFileLength(filePath);

Future<String> computeFileSha256(String filePath) =>
    impl.computeFileSha256(filePath);

Future<void> renameTempFile(String partPath, String finalPath) =>
    impl.renameTempFile(partPath, finalPath);

Future<void> deleteFileIfExists(String filePath) =>
    impl.deleteFileIfExists(filePath);

Future<int?> downloadToFile({
  required Dio dio,
  required String url,
  required String savePath,
  CancelToken? cancelToken,
  void Function(int received, int total)? onProgress,
}) => impl.downloadToFile(
  dio: dio,
  url: url,
  savePath: savePath,
  cancelToken: cancelToken,
  onProgress: onProgress,
);
