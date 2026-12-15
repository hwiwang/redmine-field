import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'app_updater/apk_downloader.dart' as apk_dl;

const String kGithubRepoOwner = 'hwiwang';
const String kGithubRepoName = 'redmine-field';
const String kGithubRepoUrl =
    'https://github.com/$kGithubRepoOwner/$kGithubRepoName';
const String kGithubReleasesLatestApi =
    'https://api.github.com/repos/$kGithubRepoOwner/$kGithubRepoName/releases/latest';
const String kGithubReleasesPageUrl =
    'https://github.com/$kGithubRepoOwner/$kGithubRepoName/releases/latest';

const List<String> kDefaultGithubMirrorPrefixes = <String>[
  'https://gh-proxy.org/',
  'https://hk.gh-proxy.org/',
  'https://ghfast.top/',
];

class ReleaseAsset {
  final String name;
  final String downloadUrl;
  final int size;

  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    this.size = 0,
  });

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) {
    return ReleaseAsset(
      name: (json['name'] ?? '').toString(),
      downloadUrl: (json['browser_download_url'] ?? '').toString(),
      size: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

class AppReleaseInfo {
  final String tagName;
  final String version;
  final String title;
  final String notes;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<ReleaseAsset> assets;
  final String? usedMirror;

  const AppReleaseInfo({
    required this.tagName,
    required this.version,
    required this.title,
    required this.notes,
    required this.htmlUrl,
    this.publishedAt,
    required this.assets,
    this.usedMirror,
  });

  factory AppReleaseInfo.fromGithubJson(
    Map<String, dynamic> json, {
    String? usedMirror,
  }) {
    final tagName = (json['tag_name'] ?? '').toString().trim();
    final rawName = (json['name'] ?? '').toString().trim();
    final rawBody = (json['body'] ?? '').toString().trim();
    final htmlUrl =
        (json['html_url'] ?? '').toString().trim().isNotEmpty
            ? (json['html_url'] ?? '').toString().trim()
            : (tagName.isNotEmpty
                  ? '$kGithubRepoUrl/releases/tag/$tagName'
                  : kGithubReleasesPageUrl);
    final publishedRaw = (json['published_at'] ?? '').toString().trim();
    final rawAssets = json['assets'];
    final assets = <ReleaseAsset>[];
    if (rawAssets is List) {
      for (final item in rawAssets) {
        if (item is Map) {
          final parsed = ReleaseAsset.fromJson(Map<String, dynamic>.from(item));
          if (parsed.name.isNotEmpty && parsed.downloadUrl.isNotEmpty) {
            assets.add(parsed);
          }
        }
      }
    }

    return AppReleaseInfo(
      tagName: tagName,
      version: AppUpdateService.normalizeVersion(tagName),
      title: rawName.isNotEmpty ? rawName : tagName,
      notes: rawBody,
      htmlUrl: htmlUrl,
      publishedAt: DateTime.tryParse(publishedRaw),
      assets: assets,
      usedMirror: usedMirror,
    );
  }
}

class UpdateCheckResult {
  final String currentVersion;
  final AppReleaseInfo latest;
  final bool hasUpdate;
  final bool isDebugChannel;
  final ReleaseAsset? matchedAndroidAsset;
  final ReleaseAsset? checksumAsset;
  final bool missingFlavorAsset;

  const UpdateCheckResult({
    required this.currentVersion,
    required this.latest,
    required this.hasUpdate,
    required this.isDebugChannel,
    this.matchedAndroidAsset,
    this.checksumAsset,
    required this.missingFlavorAsset,
  });
}

class ApkDownloadResult {
  final String filePath;
  final bool sha256Verified;
  final String? usedMirror;

  const ApkDownloadResult({
    required this.filePath,
    required this.sha256Verified,
    this.usedMirror,
  });
}

class AppUpdateException implements Exception {
  final String message;
  final String fallbackUrl;

  const AppUpdateException(
    this.message, {
    this.fallbackUrl = kGithubReleasesPageUrl,
  });

  @override
  String toString() => message;
}

class AppUpdateService {
  final Dio _dio;
  final List<String> mirrorPrefixes;
  final Future<String> Function()? tempDirPathProvider;

  AppUpdateService({
    Dio? dio,
    List<String>? mirrorPrefixes,
    this.tempDirPathProvider,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 12),
               sendTimeout: const Duration(seconds: 10),
             ),
           ),
       mirrorPrefixes = mirrorPrefixes ?? kDefaultGithubMirrorPrefixes;

  static String normalizeVersion(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('v') || trimmed.startsWith('V')) {
      trimmed = trimmed.substring(1);
    }
    final plusIdx = trimmed.indexOf('+');
    if (plusIdx >= 0) {
      trimmed = trimmed.substring(0, plusIdx);
    }
    final dashIdx = trimmed.indexOf('-');
    if (dashIdx >= 0) {
      trimmed = trimmed.substring(0, dashIdx);
    }
    return trimmed.trim();
  }

  static List<int> _parseVersionSegments(String raw) {
    final normalized = normalizeVersion(raw);
    if (normalized.isEmpty) return const [0];
    return normalized
        .split('.')
        .map((part) {
          final match = RegExp(r'^(\d+)').firstMatch(part.trim());
          if (match == null) return 0;
          return int.tryParse(match.group(1)!) ?? 0;
        })
        .toList(growable: false);
  }

  static int compareVersions(String a, String b) {
    final segA = _parseVersionSegments(a);
    final segB = _parseVersionSegments(b);
    final maxLen = segA.length > segB.length ? segA.length : segB.length;
    for (var i = 0; i < maxLen; i++) {
      final va = i < segA.length ? segA[i] : 0;
      final vb = i < segB.length ? segB[i] : 0;
      if (va != vb) return va.compareTo(vb);
    }
    return 0;
  }

  static ReleaseAsset? matchAndroidAsset(
    List<ReleaseAsset> assets, {
    required bool isDebugBuild,
  }) {
    final apks = assets
        .where((a) => a.name.toLowerCase().endsWith('.apk'))
        .toList(growable: false);
    if (apks.isEmpty) return null;

    if (isDebugBuild) {
      for (final asset in apks) {
        if (asset.name.toLowerCase().endsWith('-android-debug.apk')) {
          return asset;
        }
      }
      for (final asset in apks) {
        if (asset.name.toLowerCase().contains('debug')) {
          return asset;
        }
      }
      return null;
    }

    for (final asset in apks) {
      final lower = asset.name.toLowerCase();
      if (lower.endsWith('-android.apk') && !lower.contains('debug')) {
        return asset;
      }
    }
    for (final asset in apks) {
      if (!asset.name.toLowerCase().contains('debug')) {
        return asset;
      }
    }
    return null;
  }

  static ReleaseAsset? matchChecksumAsset(List<ReleaseAsset> assets) {
    for (final asset in assets) {
      if (asset.name.toUpperCase() == 'SHA256SUMS.TXT') {
        return asset;
      }
    }
    return null;
  }

  static Map<String, String> parseSha256Sums(String content) {
    final map = <String, String>{};
    final lineRegex = RegExp(r'^([a-fA-F0-9]{64})\s+\*?(.+)$');
    for (final rawLine in const LineSplitter().convert(content)) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;
      final match = lineRegex.firstMatch(line);
      if (match == null) continue;
      final hash = match.group(1)!.toLowerCase();
      final rawName = match.group(2)!.trim();
      if (rawName.isNotEmpty) {
        final baseName = p.posix.basename(rawName.replaceAll('\\', '/'));
        map[baseName] = hash;
      }
    }
    return map;
  }

  static String? _mirrorLabel(String? prefix) {
    if (prefix == null || prefix.isEmpty) return null;
    return Uri.tryParse(prefix)?.host ?? prefix;
  }

  static String _applyMirrorPrefix(String prefix, String url) {
    final normalizedPrefix = prefix.endsWith('/') ? prefix : '$prefix/';
    return '$normalizedPrefix$url';
  }

  Future<UpdateCheckResult> checkForUpdate({
    required String currentVersion,
    bool? isDebugBuild,
  }) async {
    final debugChannel = isDebugBuild ?? kDebugMode;
    Object? lastError;

    // 1. Direct GitHub API, then mirror-prefixed GitHub API.
    final apiCandidates = <({String url, String? mirror})>[
      (url: kGithubReleasesLatestApi, mirror: null),
      for (final prefix in mirrorPrefixes)
        (
          url: _applyMirrorPrefix(prefix, kGithubReleasesLatestApi),
          mirror: _mirrorLabel(prefix),
        ),
    ];

    AppReleaseInfo? release;
    for (final candidate in apiCandidates) {
      try {
        final response = await _dio.get<dynamic>(
          candidate.url,
          options: Options(
            responseType: ResponseType.json,
            headers: const {
              'Accept': 'application/vnd.github+json',
              'Cache-Control': 'no-cache',
            },
            connectTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 10),
          ),
        );
        final decoded = _decodeJsonMap(response.data);
        if (decoded != null && (decoded['tag_name'] ?? '').toString().isNotEmpty) {
          release = AppReleaseInfo.fromGithubJson(
            decoded,
            usedMirror: candidate.mirror,
          );
          break;
        }
      } catch (e) {
        lastError = e;
      }
    }

    // 2. Fallback: GitHub Releases latest HTML/redirect (direct then mirrors).
    if (release == null) {
      final htmlCandidates = <({String? prefix, String? mirror})>[
        (prefix: null, mirror: null),
        for (final prefix in mirrorPrefixes)
          (prefix: prefix, mirror: _mirrorLabel(prefix)),
      ];

      for (final candidate in htmlCandidates) {
        try {
          final targetUrl = candidate.prefix == null
              ? kGithubReleasesPageUrl
              : _applyMirrorPrefix(candidate.prefix!, kGithubReleasesPageUrl);
          final response = await _dio.get<String>(
            targetUrl,
            options: Options(
              responseType: ResponseType.plain,
              headers: const {'Cache-Control': 'no-cache'},
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 10),
              followRedirects: true,
            ),
          );
          final body = response.data ?? '';
          final tag =
              _extractTagFromText(response.realUri.toString()) ??
              _extractTagFromText(body);
          if (tag == null || tag.isEmpty) continue;

          var assets = _extractAssetsFromHtml(body, tag);
          if (assets.isEmpty) {
            assets = await _tryFetchExpandedAssets(
              tag: tag,
              mirrorPrefix: candidate.prefix,
            );
          }
          if (assets.isEmpty && !debugChannel) {
            assets = [
              ReleaseAsset(
                name: 'redmine-field-$tag-android.apk',
                downloadUrl:
                    '$kGithubRepoUrl/releases/download/$tag/redmine-field-$tag-android.apk',
              ),
              ReleaseAsset(
                name: 'SHA256SUMS.txt',
                downloadUrl:
                    '$kGithubRepoUrl/releases/download/$tag/SHA256SUMS.txt',
              ),
            ];
          }

          release = AppReleaseInfo(
            tagName: tag,
            version: normalizeVersion(tag),
            title: 'Redmine Field $tag',
            notes: '',
            htmlUrl: '$kGithubRepoUrl/releases/tag/$tag',
            assets: assets,
            usedMirror: candidate.mirror,
          );
          break;
        } catch (e) {
          lastError = e;
        }
      }
    }

    if (release == null) {
      throw AppUpdateException(
        _formatNetworkError(lastError),
        fallbackUrl: kGithubReleasesPageUrl,
      );
    }

    final hasUpdate = compareVersions(release.version, currentVersion) > 0;
    final matchedAsset = matchAndroidAsset(
      release.assets,
      isDebugBuild: debugChannel,
    );
    final checksumAsset = matchChecksumAsset(release.assets);
    final missingFlavorAsset =
        hasUpdate && debugChannel && matchedAsset == null;

    return UpdateCheckResult(
      currentVersion: normalizeVersion(currentVersion),
      latest: release,
      hasUpdate: hasUpdate,
      isDebugChannel: debugChannel,
      matchedAndroidAsset: matchedAsset,
      checksumAsset: checksumAsset,
      missingFlavorAsset: missingFlavorAsset,
    );
  }

  Future<ApkDownloadResult> downloadAndVerifyApk({
    required ReleaseAsset asset,
    ReleaseAsset? checksumAsset,
    void Function(int received, int total)? onProgress,
    void Function(String? mirrorName)? onSourceChanged,
    void Function()? onVerifying,
    CancelToken? cancelToken,
  }) async {
    final updatesDir = await apk_dl.prepareUpdateCacheDir(tempDirPathProvider);
    final safeName = p.basename(asset.name);
    final partPath = p.join(updatesDir, '$safeName.part');
    final finalPath = p.join(updatesDir, safeName);

    String? expectedSha256;
    if (checksumAsset != null && checksumAsset.downloadUrl.isNotEmpty) {
      expectedSha256 = await _fetchExpectedSha256(
        checksumUrl: checksumAsset.downloadUrl,
        targetAssetName: safeName,
        cancelToken: cancelToken,
      );
    }

    final candidates = <({String url, String? mirror})>[
      (url: asset.downloadUrl, mirror: null),
      for (final prefix in mirrorPrefixes)
        (
          url: _applyMirrorPrefix(prefix, asset.downloadUrl),
          mirror: _mirrorLabel(prefix),
        ),
    ];

    Object? lastError;
    for (final candidate in candidates) {
      if (cancelToken?.isCancelled ?? false) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(path: candidate.url),
          reason: 'cancelled',
        );
      }

      onSourceChanged?.call(candidate.mirror);
      await apk_dl.deleteFileIfExists(partPath);

      try {
        final responseContentLength = await apk_dl.downloadToFile(
          dio: _dio,
          url: candidate.url,
          savePath: partPath,
          cancelToken: cancelToken,
          onProgress: (received, total) {
            final effectiveTotal = total > 0 ? total : asset.size;
            onProgress?.call(received, effectiveTotal);
          },
        );

        onVerifying?.call();

        final length = await apk_dl.readFileLength(partPath);
        if (length <= 0) {
          throw const AppUpdateException('Downloaded file is empty');
        }
        if (responseContentLength != null &&
            responseContentLength > 0 &&
            length != responseContentLength) {
          throw AppUpdateException(
            'Download truncated: expected $responseContentLength bytes, got $length',
          );
        }

        final isValidZip = await apk_dl.verifyZipMagicBytes(partPath);
        if (!isValidZip) {
          throw const AppUpdateException(
            'Invalid APK package header (expected PK zip archive)',
          );
        }

        var sha256Verified = false;
        if (expectedSha256 != null) {
          final actualHash = await apk_dl.computeFileSha256(partPath);
          if (actualHash != expectedSha256) {
            throw AppUpdateException(
              'SHA-256 mismatch: expected $expectedSha256, got $actualHash',
            );
          }
          sha256Verified = true;
        } else if ((responseContentLength == null ||
                responseContentLength <= 0) &&
            asset.size > 0 &&
            length != asset.size) {
          // Only fall back to API metadata size when neither Content-Length
          // nor SHA256SUMS.txt is available to validate the payload.
          throw AppUpdateException(
            'Size mismatch: expected ${asset.size}, got $length',
          );
        }

        await apk_dl.renameTempFile(partPath, finalPath);
        return ApkDownloadResult(
          filePath: finalPath,
          sha256Verified: sha256Verified,
          usedMirror: candidate.mirror,
        );
      } on DioException catch (e) {
        await apk_dl.deleteFileIfExists(partPath);
        if (CancelToken.isCancel(e)) {
          rethrow;
        }
        lastError = e;
      } catch (e) {
        await apk_dl.deleteFileIfExists(partPath);
        lastError = e;
      }
    }

    throw AppUpdateException(
      _formatNetworkError(lastError),
      fallbackUrl: asset.downloadUrl,
    );
  }

  Future<String?> _fetchExpectedSha256({
    required String checksumUrl,
    required String targetAssetName,
    CancelToken? cancelToken,
  }) async {
    final candidates = <String>[
      checksumUrl,
      for (final prefix in mirrorPrefixes)
        _applyMirrorPrefix(prefix, checksumUrl),
    ];

    for (final url in candidates) {
      if (cancelToken?.isCancelled ?? false) return null;
      try {
        final response = await _dio.get<String>(
          url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            headers: const {'Cache-Control': 'no-cache'},
            connectTimeout: const Duration(seconds: 8),
            receiveTimeout: const Duration(seconds: 10),
          ),
        );
        final body = response.data;
        if (body != null && body.isNotEmpty) {
          final map = parseSha256Sums(body);
          final hash = map[targetAssetName];
          if (hash != null) return hash;
        }
      } on DioException catch (e) {
        if (CancelToken.isCancel(e)) rethrow;
      } catch (_) {}
    }
    return null;
  }

  Future<List<ReleaseAsset>> _tryFetchExpandedAssets({
    required String tag,
    String? mirrorPrefix,
  }) async {
    final baseUrl =
        '$kGithubRepoUrl/releases/expanded_assets/$tag';
    final url = mirrorPrefix == null
        ? baseUrl
        : _applyMirrorPrefix(mirrorPrefix, baseUrl);
    try {
      final response = await _dio.get<String>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'Cache-Control': 'no-cache'},
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      return _extractAssetsFromHtml(response.data ?? '', tag);
    } catch (_) {
      return const [];
    }
  }

  static Map<String, dynamic>? _decodeJsonMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().startsWith('{')) {
      try {
        final parsed = jsonDecode(data);
        if (parsed is Map) return Map<String, dynamic>.from(parsed);
      } catch (_) {}
    }
    return null;
  }

  static String? _extractTagFromText(String text) {
    final match = RegExp(
      r'/hwiwang/redmine-field/releases/tag/(v?[0-9]+(?:\.[0-9]+)*(?:[+\-][A-Za-z0-9.]+)?)',
    ).firstMatch(text);
    return match?.group(1);
  }

  static List<ReleaseAsset> _extractAssetsFromHtml(String html, String tag) {
    final escapedTag = RegExp.escape(tag);
    final regex = RegExp(
      '/hwiwang/redmine-field/releases/download/$escapedTag/([^"\'\\s<>?]+)',
    );
    final seen = <String>{};
    final assets = <ReleaseAsset>[];
    for (final match in regex.allMatches(html)) {
      final encodedName = match.group(1);
      if (encodedName == null || encodedName.isEmpty) continue;
      final name = Uri.decodeComponent(encodedName);
      if (!seen.add(name)) continue;
      assets.add(
        ReleaseAsset(
          name: name,
          downloadUrl:
              '$kGithubRepoUrl/releases/download/$tag/$encodedName',
        ),
      );
    }
    return assets;
  }

  static String _formatNetworkError(Object? error) {
    if (error is AppUpdateException) return error.message;
    if (error is DioException) {
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return 'Request timed out (${error.message ?? 'timeout'})';
      }
      final status = error.response?.statusCode;
      if (status != null) {
        return 'HTTP $status';
      }
      return error.message ?? 'Network error';
    }
    return error?.toString() ?? 'Unknown error';
  }
}
