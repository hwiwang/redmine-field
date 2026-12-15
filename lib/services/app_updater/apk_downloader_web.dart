import 'package:dio/dio.dart';

Future<String> prepareUpdateCacheDir(
  Future<String> Function()? tempDirPathProvider,
) async => throw UnsupportedError('APK download is not supported on Web');

Future<bool> verifyZipMagicBytes(String filePath) async => false;

Future<int> readFileLength(String filePath) async => 0;

Future<String> computeFileSha256(String filePath) async => '';

Future<void> renameTempFile(String partPath, String finalPath) async {}

Future<void> deleteFileIfExists(String filePath) async {}

Future<void> downloadToFile({
  required Dio dio,
  required String url,
  required String savePath,
  CancelToken? cancelToken,
  void Function(int received, int total)? onProgress,
}) async => throw UnsupportedError('APK download is not supported on Web');
