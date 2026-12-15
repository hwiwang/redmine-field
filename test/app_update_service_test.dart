import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:redmine_field/services/app_update_service.dart';

class _StubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _StubAdapter(this.handler);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json; charset=utf-8'],
    },
  );
}

ResponseBody _bytesResponse(Uint8List bytes, {int statusCode = 200}) {
  return ResponseBody.fromBytes(
    bytes,
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/octet-stream'],
      Headers.contentLengthHeader: ['${bytes.length}'],
    },
  );
}

void main() {
  group('AppUpdateService version and asset helpers', () {
    test('compareVersions handles prefixes, builds, and multi-digit segments', () {
      expect(AppUpdateService.compareVersions('v1.0.2', '1.0.1'), greaterThan(0));
      expect(AppUpdateService.compareVersions('1.0.10', '1.0.9'), greaterThan(0));
      expect(AppUpdateService.compareVersions('1.0.1+2', 'v1.0.1'), equals(0));
      expect(AppUpdateService.compareVersions('1.0.1', '1.0.2'), lessThan(0));
      expect(AppUpdateService.compareVersions('2.0.0', '1.9.9'), greaterThan(0));
    });

    test('matchAndroidAsset strictly separates Release and Debug APKs', () {
      const assets = [
        ReleaseAsset(
          name: 'redmine-field-v1.0.2-android.apk',
          downloadUrl: 'https://example.com/release.apk',
          size: 100,
        ),
        ReleaseAsset(
          name: 'redmine-field-v1.0.2-android-debug.apk',
          downloadUrl: 'https://example.com/debug.apk',
          size: 200,
        ),
        ReleaseAsset(
          name: 'SHA256SUMS.txt',
          downloadUrl: 'https://example.com/SHA256SUMS.txt',
          size: 10,
        ),
      ];

      expect(
        AppUpdateService.matchAndroidAsset(assets, isDebugBuild: false)?.name,
        'redmine-field-v1.0.2-android.apk',
      );
      expect(
        AppUpdateService.matchAndroidAsset(assets, isDebugBuild: true)?.name,
        'redmine-field-v1.0.2-android-debug.apk',
      );

      final releaseOnly = [assets.first, assets.last];
      expect(
        AppUpdateService.matchAndroidAsset(releaseOnly, isDebugBuild: true),
        isNull,
      );
    });

    test('parseSha256Sums parses GNU and asterisk checksum lines', () {
      const raw = '''
aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  redmine-field-v1.0.2-android.apk
BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB *dir/redmine-field-v1.0.2-android-debug.apk
invalid line
''';
      final parsed = AppUpdateService.parseSha256Sums(raw);
      expect(
        parsed['redmine-field-v1.0.2-android.apk'],
        'a' * 64,
      );
      expect(
        parsed['redmine-field-v1.0.2-android-debug.apk'],
        'b' * 64,
      );
      expect(parsed.length, 2);
    });
  });

  group('AppUpdateService checkForUpdate', () {
    test('returns latest release on direct GitHub API success', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        expect(options.uri.toString(), kGithubReleasesLatestApi);
        return _jsonResponse({
          'tag_name': 'v1.0.2',
          'name': 'Redmine Field v1.0.2',
          'body': '- 修复若干问题',
          'html_url': 'https://github.com/hwiwang/redmine-field/releases/tag/v1.0.2',
          'assets': [
            {
              'name': 'redmine-field-v1.0.2-android.apk',
              'browser_download_url':
                  'https://github.com/hwiwang/redmine-field/releases/download/v1.0.2/redmine-field-v1.0.2-android.apk',
              'size': 70000000,
            },
            {
              'name': 'SHA256SUMS.txt',
              'browser_download_url':
                  'https://github.com/hwiwang/redmine-field/releases/download/v1.0.2/SHA256SUMS.txt',
              'size': 128,
            },
          ],
        });
      });

      final service = AppUpdateService(dio: dio);
      final releaseResult = await service.checkForUpdate(
        currentVersion: '1.0.1',
        isDebugBuild: false,
      );

      expect(releaseResult.hasUpdate, isTrue);
      expect(releaseResult.latest.version, '1.0.2');
      expect(releaseResult.latest.usedMirror, isNull);
      expect(
        releaseResult.matchedAndroidAsset?.name,
        'redmine-field-v1.0.2-android.apk',
      );
      expect(releaseResult.missingFlavorAsset, isFalse);

      final debugResult = await service.checkForUpdate(
        currentVersion: '1.0.1',
        isDebugBuild: true,
      );
      expect(debugResult.hasUpdate, isTrue);
      expect(debugResult.matchedAndroidAsset, isNull);
      expect(debugResult.missingFlavorAsset, isTrue);
    });

    test('falls back to mirror API when direct API fails', () async {
      final requestedUrls = <String>[];
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final url = options.uri.toString();
        requestedUrls.add(url);
        if (url == kGithubReleasesLatestApi) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'Simulated GFW block',
          );
        }
        if (url == 'https://mirror1.example/$kGithubReleasesLatestApi') {
          return _jsonResponse({
            'tag_name': 'v1.0.2',
            'name': 'Redmine Field v1.0.2',
            'body': 'Mirror release notes',
            'assets': [
              {
                'name': 'redmine-field-v1.0.2-android-debug.apk',
                'browser_download_url':
                    'https://github.com/hwiwang/redmine-field/releases/download/v1.0.2/redmine-field-v1.0.2-android-debug.apk',
                'size': 1024,
              },
            ],
          });
        }
        return _jsonResponse({}, statusCode: 404);
      });

      final service = AppUpdateService(
        dio: dio,
        mirrorPrefixes: const ['https://mirror1.example/'],
      );
      final result = await service.checkForUpdate(
        currentVersion: '1.0.1',
        isDebugBuild: true,
      );

      expect(requestedUrls.first, kGithubReleasesLatestApi);
      expect(result.hasUpdate, isTrue);
      expect(result.latest.usedMirror, 'mirror1.example');
      expect(
        result.matchedAndroidAsset?.name,
        'redmine-field-v1.0.2-android-debug.apk',
      );
    });

    test('falls back to HTML release page when all API endpoints fail', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final url = options.uri.toString();
        if (url.contains('api.github.com')) {
          throw DioException.connectionTimeout(
            timeout: const Duration(seconds: 5),
            requestOptions: options,
          );
        }
        if (url == kGithubReleasesPageUrl) {
          return ResponseBody.fromString(
            '<a href="/hwiwang/redmine-field/releases/tag/v1.0.3">v1.0.3</a>'
            '<a href="/hwiwang/redmine-field/releases/download/v1.0.3/redmine-field-v1.0.3-android.apk">APK</a>',
            200,
            headers: {
              Headers.contentTypeHeader: ['text/html'],
            },
          );
        }
        return ResponseBody.fromString('not found', 404);
      });

      final service = AppUpdateService(
        dio: dio,
        mirrorPrefixes: const ['https://mirror1.example/'],
      );
      final result = await service.checkForUpdate(
        currentVersion: '1.0.1',
        isDebugBuild: false,
      );

      expect(result.hasUpdate, isTrue);
      expect(result.latest.tagName, 'v1.0.3');
      expect(
        result.matchedAndroidAsset?.downloadUrl,
        'https://github.com/hwiwang/redmine-field/releases/download/v1.0.3/redmine-field-v1.0.3-android.apk',
      );
    });
  });

  group('AppUpdateService downloadAndVerifyApk', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('redmine_field_upd_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('falls back to mirror on invalid header / failure and verifies SHA-256',
        () async {
      final validApkBytes = Uint8List.fromList([
        0x50, 0x4B, 0x03, 0x04, // PK\x03\x04
        ...List<int>.generate(60, (i) => i),
      ]);
      final expectedHash = sha256.convert(validApkBytes).toString().toLowerCase();
      final badHtmlBytes = Uint8List.fromList(utf8.encode('<html>blocked</html>'));

      const assetUrl =
          'https://github.com/hwiwang/redmine-field/releases/download/v1.0.2/redmine-field-v1.0.2-android.apk';
      const checksumUrl =
          'https://github.com/hwiwang/redmine-field/releases/download/v1.0.2/SHA256SUMS.txt';

      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final url = options.uri.toString();
        if (url == checksumUrl) {
          return ResponseBody.fromString(
            '$expectedHash  redmine-field-v1.0.2-android.apk\n',
            200,
          );
        }
        if (url == assetUrl) {
          // Direct returns blocked HTML instead of APK
          return _bytesResponse(badHtmlBytes);
        }
        if (url == 'https://mirror.example/$assetUrl') {
          return _bytesResponse(validApkBytes);
        }
        return ResponseBody.fromString('error', 500);
      });

      final sourceChanges = <String?>[];
      final service = AppUpdateService(
        dio: dio,
        mirrorPrefixes: const ['https://mirror.example/'],
        tempDirPathProvider: () async => tempDir.path,
      );

      final result = await service.downloadAndVerifyApk(
        asset: ReleaseAsset(
          name: 'redmine-field-v1.0.2-android.apk',
          downloadUrl: assetUrl,
          size: validApkBytes.length,
        ),
        checksumAsset: const ReleaseAsset(
          name: 'SHA256SUMS.txt',
          downloadUrl: checksumUrl,
        ),
        onSourceChanged: sourceChanges.add,
      );

      expect(sourceChanges, [null, 'mirror.example']);
      expect(result.sha256Verified, isTrue);
      expect(result.usedMirror, 'mirror.example');
      expect(await File(result.filePath).exists(), isTrue);
    });

    test('rejects tampered APK when SHA-256 does not match SHA256SUMS.txt',
        () async {
      final tamperedBytes = Uint8List.fromList([
        0x50, 0x4B, 0x03, 0x04,
        1, 2, 3, 4, 5, 6, 7, 8,
      ]);
      const assetUrl =
          'https://github.com/hwiwang/redmine-field/releases/download/v1.0.2/redmine-field-v1.0.2-android.apk';
      const checksumUrl =
          'https://github.com/hwiwang/redmine-field/releases/download/v1.0.2/SHA256SUMS.txt';

      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        final url = options.uri.toString();
        if (url.contains('SHA256SUMS.txt')) {
          return ResponseBody.fromString(
            '${'f' * 64}  redmine-field-v1.0.2-android.apk\n',
            200,
          );
        }
        return _bytesResponse(tamperedBytes);
      });

      final service = AppUpdateService(
        dio: dio,
        mirrorPrefixes: const [],
        tempDirPathProvider: () async => tempDir.path,
      );

      await expectLater(
        service.downloadAndVerifyApk(
          asset: ReleaseAsset(
            name: 'redmine-field-v1.0.2-android.apk',
            downloadUrl: assetUrl,
            size: tamperedBytes.length,
          ),
          checksumAsset: const ReleaseAsset(
            name: 'SHA256SUMS.txt',
            downloadUrl: checksumUrl,
          ),
        ),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            contains('SHA-256 mismatch'),
          ),
        ),
      );
    });

    test(
        'succeeds when stale asset.size differs but Content-Length, PK header, and SHA256SUMS.txt match',
        () async {
      final validApkBytes = Uint8List.fromList([
        0x50, 0x4B, 0x03, 0x04, // PK\x03\x04
        ...List<int>.generate(120, (i) => (i * 3) & 0xFF),
      ]);
      final expectedHash = sha256.convert(validApkBytes).toString().toLowerCase();

      const assetUrl =
          'https://github.com/hwiwang/redmine-field/releases/download/v1.0.3/redmine-field-v1.0.3-android.apk';
      const checksumUrl =
          'https://github.com/hwiwang/redmine-field/releases/download/v1.0.3/SHA256SUMS.txt';

      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        expect(options.headers['Cache-Control'], 'no-cache');
        final url = options.uri.toString();
        if (url == checksumUrl) {
          return ResponseBody.fromString(
            '$expectedHash  redmine-field-v1.0.3-android.apk\n',
            200,
          );
        }
        return _bytesResponse(validApkBytes);
      });

      final service = AppUpdateService(
        dio: dio,
        mirrorPrefixes: const [],
        tempDirPathProvider: () async => tempDir.path,
      );

      final result = await service.downloadAndVerifyApk(
        asset: const ReleaseAsset(
          name: 'redmine-field-v1.0.3-android.apk',
          downloadUrl: assetUrl,
          size: 70375209, // stale API size before CI overwrite
        ),
        checksumAsset: const ReleaseAsset(
          name: 'SHA256SUMS.txt',
          downloadUrl: checksumUrl,
        ),
      );

      expect(result.sha256Verified, isTrue);
      expect(await File(result.filePath).length(), validApkBytes.length);
    });

    test('rejects truncated download when file length is less than Content-Length',
        () async {
      final truncatedBytes = Uint8List.fromList([
        0x50, 0x4B, 0x03, 0x04,
        1, 2, 3, 4,
      ]);
      const assetUrl =
          'https://github.com/hwiwang/redmine-field/releases/download/v1.0.3/redmine-field-v1.0.3-android.apk';

      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        return ResponseBody.fromBytes(
          truncatedBytes,
          200,
          headers: {
            Headers.contentTypeHeader: ['application/octet-stream'],
            Headers.contentLengthHeader: ['99999'],
          },
        );
      });

      final service = AppUpdateService(
        dio: dio,
        mirrorPrefixes: const [],
        tempDirPathProvider: () async => tempDir.path,
      );

      await expectLater(
        service.downloadAndVerifyApk(
          asset: const ReleaseAsset(
            name: 'redmine-field-v1.0.3-android.apk',
            downloadUrl: assetUrl,
          ),
        ),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            contains('Download truncated'),
          ),
        ),
      );
    });
  });
}
