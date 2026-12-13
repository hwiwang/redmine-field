import 'dart:typed_data';
import 'package:dio/dio.dart';

Future<void> writeFileBytes(String filePath, Uint8List bytes) {
  throw UnsupportedError('Direct filesystem write is not used on Web');
}

Future<Uint8List> readFileBytes(String filePath) {
  throw UnsupportedError('Direct filesystem read is not used on Web');
}

Future<bool> fileExists(String filePath) async => false;

Future<void> deleteFile(String filePath) async {}

Future<Uint8List> readWebUriBytes(String uri) async {
  final dio = Dio();
  final res = await dio.get<List<int>>(
    uri,
    options: Options(responseType: ResponseType.bytes),
  );
  return Uint8List.fromList(res.data ?? const []);
}
