import 'package:dio/dio.dart';

/// No-op on Web: browsers manage TLS validation and do not expose `dart:io` HttpClient.
void configurePlatformHttpAdapter(Dio dio, {required bool allowUnsafeSsl}) {}
