import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

void configurePlatformHttpAdapter(Dio dio, {required bool allowUnsafeSsl}) {
  dio.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient();
      if (allowUnsafeSsl) {
        client.badCertificateCallback =
            (X509Certificate cert, String host, int port) => true;
      }
      return client;
    },
  );
}
