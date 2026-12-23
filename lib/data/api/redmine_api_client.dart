import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'http_adapter_io.dart'
    if (dart.library.html) 'http_adapter_web.dart';
import '../models/redmine_models.dart';
import '../../services/local_file_store.dart';
import '../../utils/redmine_form_schema_parser.dart';
import '../../utils/redmine_validation_helper.dart';

class RedmineIssuesPage {
  final List<RedmineIssue> issues;
  final int totalCount;
  final int serverTotalCount;
  final int offset;
  final int nextServerOffset;
  final int limit;
  final bool hasMore;
  final bool isSearchFiltered;

  const RedmineIssuesPage({
    required this.issues,
    required this.totalCount,
    int? serverTotalCount,
    required this.offset,
    int? nextServerOffset,
    required this.limit,
    bool? hasMore,
    this.isSearchFiltered = false,
  })  : serverTotalCount = serverTotalCount ?? totalCount,
        nextServerOffset = nextServerOffset ?? (offset + issues.length),
        hasMore = hasMore ?? ((offset + issues.length) < totalCount);
}

class UploadedFileToken {
  final String token;
  final String filename;

  const UploadedFileToken({required this.token, required this.filename});
}

class RedmineApiClient {
  final ServerConnection server;
  final bool _isWeb;
  late final Dio _dio;
  String? _webSessionCookie;

  RedmineApiClient(
    this.server, {
    Dio? dioOverride,
    bool isWebOverride = kIsWeb,
  }) : _isWeb = isWebOverride {
    final headers = <String, dynamic>{
      'Accept': 'application/json',
    };
    if (server.authType == ServerAuthType.apiKey) {
      headers['X-Redmine-API-Key'] = server.apiKey.trim();
    } else {
      final creds =
          base64Encode(utf8.encode('${server.username}:${server.password}'));
      headers['Authorization'] = 'Basic $creds';
    }

    final resolved = resolveEffectiveEndpoint(
      server.normalizedBaseUrl,
      isWeb: kIsWeb,
      webOrigin: kIsWeb ? Uri.base.origin : '',
    );
    if (resolved.proxyTargetHeader != null) {
      headers['X-Redmine-Target'] = resolved.proxyTargetHeader!;
    }

    _dio = dioOverride ??
        Dio(
          BaseOptions(
            baseUrl: resolved.baseUrl,
            connectTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(seconds: 45),
            sendTimeout: const Duration(seconds: 60),
            headers: headers,
          ),
        );

    if (dioOverride == null) {
      configurePlatformHttpAdapter(
        _dio,
        allowUnsafeSsl: server.allowUnsafeSsl,
      );
    }
  }

  /// Resolves effective Dio `baseUrl` and optional `X-Redmine-Target` proxy header.
  static ({String baseUrl, String? proxyTargetHeader}) resolveEffectiveEndpoint(
    String rawBaseUrl, {
    required bool isWeb,
    required String webOrigin,
  }) {
    final rawUrl = rawBaseUrl.trim();
    if (!isWeb || rawUrl.isEmpty) {
      return (baseUrl: rawUrl, proxyTargetHeader: null);
    }
    final proxyIdx = rawUrl.indexOf('/redmine-proxy');
    if (proxyIdx >= 0) {
      return (
        baseUrl: rawUrl.substring(0, proxyIdx + '/redmine-proxy'.length),
        proxyTargetHeader: null,
      );
    }
    if (webOrigin.isNotEmpty && !rawUrl.startsWith(webOrigin)) {
      return (
        baseUrl: '$webOrigin/redmine-proxy',
        proxyTargetHeader: rawUrl,
      );
    }
    return (baseUrl: rawUrl, proxyTargetHeader: null);
  }

  Future<RedmineMetadata> getMetadata({
    bool requireAuthenticatedUser = false,
  }) async {
    RedmineUser? user;
    Response<Map<String, dynamic>> projRes;

    if (requireAuthenticatedUser) {
      final userProbeFuture = _probeCurrentUser();
      final projProbeFuture = _probeProjects();
      final userProbe = await userProbeFuture;
      final projProbe = await projProbeFuture;

      if (userProbe.user != null && userProbe.user!.isAuthenticated) {
        user = userProbe.user;
        if (projProbe.error != null) {
          throw projProbe.error!;
        }
        projRes = projProbe.response!;
      } else {
        final userErr = userProbe.error;
        if (userErr is DioException && userProbe.statusCode == null) {
          throw userErr;
        }
        final code = userProbe.statusCode;
        if (projProbe.response != null) {
          throw RedmineAuthVerificationException(
            issue: RedmineAuthVerificationIssue.anonymousFallback,
            statusCode: code,
          );
        }
        if (code == 403) {
          throw const RedmineAuthVerificationException(
            issue: RedmineAuthVerificationIssue.forbidden,
            statusCode: 403,
          );
        }
        if (code == 401) {
          throw const RedmineAuthVerificationException(
            issue: RedmineAuthVerificationIssue.unauthorized,
            statusCode: 401,
          );
        }
        if (userErr != null) {
          throw userErr;
        }
        throw RedmineAuthVerificationException(
          issue: RedmineAuthVerificationIssue.anonymousFallback,
          statusCode: code,
        );
      }

      final trackerFuture = _dio.get<Map<String, dynamic>>('/trackers.json');
      final statusFuture = _dio.get<Map<String, dynamic>>('/issue_statuses.json');
      final priorityFuture =
          _dio.get<Map<String, dynamic>>('/enumerations/issue_priorities.json');
      final cfFuture = _requestOptionalJson('/custom_fields.json');

      final trackerRes = await trackerFuture;
      final statusRes = await statusFuture;
      final priorityRes = await priorityFuture;
      final cfJson = await cfFuture;

      return _buildMetadataFromResponses(
        user: user,
        projRes: projRes,
        trackerRes: trackerRes,
        statusRes: statusRes,
        priorityRes: priorityRes,
        cfJson: cfJson,
      );
    }

    final userFuture = _requestOptionalJson('/users/current.json');
    final projFuture = _dio.get<Map<String, dynamic>>(
      '/projects.json',
      queryParameters: {
        'limit': 100,
        'include': 'trackers,issue_custom_fields',
      },
    );
    final trackerFuture = _dio.get<Map<String, dynamic>>('/trackers.json');
    final statusFuture = _dio.get<Map<String, dynamic>>('/issue_statuses.json');
    final priorityFuture =
        _dio.get<Map<String, dynamic>>('/enumerations/issue_priorities.json');
    final cfFuture = _requestOptionalJson('/custom_fields.json');

    final userJson = await userFuture;
    projRes = await projFuture;
    final trackerRes = await trackerFuture;
    final statusRes = await statusFuture;
    final priorityRes = await priorityFuture;
    final cfJson = await cfFuture;

    final userMap = userJson?['user'];
    final parsedUser = userMap is Map<String, dynamic>
        ? RedmineUser.fromJson(userMap)
        : null;
    user = (parsedUser != null && parsedUser.isAuthenticated) ? parsedUser : null;

    return _buildMetadataFromResponses(
      user: user,
      projRes: projRes,
      trackerRes: trackerRes,
      statusRes: statusRes,
      priorityRes: priorityRes,
      cfJson: cfJson,
    );
  }

  Future<({RedmineUser? user, int? statusCode, Object? error})>
      _probeCurrentUser() async {
    try {
      final res = await _dio.get<dynamic>('/users/current.json');
      final data = res.data;
      if (data is Map<String, dynamic>) {
        final userMap = data['user'];
        if (userMap is Map<String, dynamic>) {
          return (
            user: RedmineUser.fromJson(userMap),
            statusCode: res.statusCode,
            error: null,
          );
        }
      }
      return (user: null, statusCode: res.statusCode, error: null);
    } on DioException catch (e) {
      return (user: null, statusCode: e.response?.statusCode, error: e);
    } catch (e) {
      return (user: null, statusCode: null, error: e);
    }
  }

  Future<({Response<Map<String, dynamic>>? response, Object? error})>
      _probeProjects() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/projects.json',
        queryParameters: {
          'limit': 100,
          'include': 'trackers,issue_custom_fields',
        },
      );
      return (response: res, error: null);
    } catch (e) {
      return (response: null, error: e);
    }
  }

  Future<RedmineMetadata> _buildMetadataFromResponses({
    required RedmineUser? user,
    required Response<Map<String, dynamic>> projRes,
    required Response<Map<String, dynamic>> trackerRes,
    required Response<Map<String, dynamic>> statusRes,
    required Response<Map<String, dynamic>> priorityRes,
    required Map<String, dynamic>? cfJson,
  }) async {
    final projects = ((projRes.data?['projects'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RedmineProject.fromJson)
        .toList();

    final trackers = ((trackerRes.data?['trackers'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RedmineTracker.fromJson)
        .toList();

    final statuses = ((statusRes.data?['issue_statuses'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RedmineStatus.fromJson)
        .toList();

    final priorities =
        ((priorityRes.data?['issue_priorities'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(RedminePriority.fromJson)
            .toList();

    var customFields = ((cfJson?['custom_fields'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(RedmineCustomFieldDef.fromJson)
        .toList();

    final hasAuthoritativeCfs = customFields.isNotEmpty;
    if (!hasAuthoritativeCfs) {
      customFields = await _inferCustomFieldsFromIssues();
    }

    return RedmineMetadata(
      user: user,
      projects: projects,
      trackers: trackers,
      statuses: statuses,
      priorities: priorities,
      customFields: customFields,
      hasAuthoritativeCustomFields: hasAuthoritativeCfs,
    );
  }

  Future<List<RedmineCustomFieldDef>> _inferCustomFieldsFromIssues() async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '/issues.json',
        queryParameters: {'limit': 100, 'status_id': '*', 'sort': 'id:desc'},
      );
      final issues = (res.data?['issues'] as List?) ?? const [];
      return _aggregateCustomFieldsFromIssueMaps(issues);
    } catch (_) {
      return const [];
    }
  }

  List<RedmineCustomFieldDef> _aggregateCustomFieldsFromIssueMaps(
    List<dynamic> issues,
  ) {
    final namesById = <int, String>{};
    final valuesById = <int, Set<String>>{};
    final order = <int>[];

    for (final raw in issues.whereType<Map<String, dynamic>>()) {
      for (final cfRaw
          in ((raw['custom_fields'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()) {
        final id = (cfRaw['id'] as num?)?.toInt() ?? 0;
        final name = ((cfRaw['name'] as String?) ?? '').trim();
        if (id <= 0) continue;
        if (!namesById.containsKey(id)) {
          namesById[id] = name;
          valuesById[id] = <String>{};
          order.add(id);
        } else if (namesById[id]!.isEmpty && name.isNotEmpty) {
          namesById[id] = name;
        }

        final rawVal = cfRaw['value'];
        if (rawVal is List) {
          for (final item in rawVal) {
            final v = item?.toString().trim() ?? '';
            if (v.isNotEmpty) valuesById[id]!.add(v);
          }
        } else if (rawVal != null) {
          final v = rawVal.toString().trim();
          if (v.isNotEmpty) valuesById[id]!.add(v);
        }
      }
    }

    return order.map((id) {
      final name = namesById[id] ?? '';
      final looksLikePic =
          RegExp(r'picture|photo|image|附件|照片', caseSensitive: false)
              .hasMatch(name);
      if (looksLikePic) {
        return RedmineCustomFieldDef(
          id: id,
          name: name,
          fieldFormat: 'attachment',
        );
      }

      final sortedValues = valuesById[id]!.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      return RedmineCustomFieldDef(
        id: id,
        name: name,
        fieldFormat: sortedValues.isNotEmpty ? 'list' : 'string',
        possibleValues: sortedValues
            .map((v) => RedmineCustomFieldPossibleValue(value: v, label: v))
            .toList(),
        allowCustomValue: true,
      );
    }).toList();
  }

  /// Dual-layer custom field schema discovery for non-admin users (and
  /// tracker/workflow-specific required field detection):
  /// 1. Primary: GET /projects/{projectId}/issues/new?issue[tracker_id]={tid}
  ///    (auto-authenticating via web session login for Basic Auth if needed)
  ///    and parse Redmine's own HTML form for exact `<select>` options and
  ///    `<span class="required"> *</span>` markers.
  /// 2. Fallback: Aggregate distinct values from project historical issues
  ///    (`/projects/{projectId}/issues.json?limit=100&status_id=*`) with
  ///    `allowCustomValue: true` so users can pick OR type new values.
  Future<ProjectFormSchema> fetchProjectFormSchema({
    required int projectId,
    int? trackerId,
  }) async {
    // Layer 1: HTML form parsing
    try {
      final htmlSchema = await _tryFetchHtmlFormSchema(
        projectId: projectId,
        trackerId: trackerId,
      );
      if (htmlSchema != null && !htmlSchema.isEmpty) {
        return htmlSchema;
      }
    } catch (_) {
      // Fall through to Layer 2
    }

    // Layer 2: Project historical issues aggregation
    return _inferProjectSchemaFromIssues(
      projectId: projectId,
      trackerId: trackerId,
    );
  }

  Future<ProjectFormSchema?> _tryFetchHtmlFormSchema({
    required int projectId,
    int? trackerId,
  }) async {
    final qp = <String, dynamic>{
      'issue[tracker_id]': ?trackerId,
      if (server.authType == ServerAuthType.apiKey &&
          server.apiKey.trim().isNotEmpty)
        'key': server.apiKey.trim(),
    };

    Future<Response<String>> requestForm() {
      final headers = <String, dynamic>{
        'Accept': 'text/html,application/xhtml+xml,*/*',
        if (!_isWeb && _webSessionCookie != null && _webSessionCookie!.isNotEmpty)
          'Cookie': _webSessionCookie!,
      };
      return _dio.get<String>(
        '/projects/$projectId/issues/new',
        queryParameters: qp,
        options: Options(
          headers: headers,
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (code) => code != null && code < 500,
        ),
      );
    }

    var res = await requestForm();
    var body = res.data ?? '';

    final needsWebLogin = res.statusCode == 401 ||
        res.statusCode == 403 ||
        RedmineFormSchemaParser.isLoginPage(body);
    if (needsWebLogin &&
        server.authType == ServerAuthType.basic &&
        server.username.trim().isNotEmpty &&
        server.password.isNotEmpty) {
      final loggedIn = await _establishWebSession();
      if (loggedIn) {
        res = await requestForm();
        body = res.data ?? '';
      }
    }

    if (res.statusCode == 200 && body.isNotEmpty) {
      return RedmineFormSchemaParser.parseNewIssueForm(body);
    }
    return null;
  }

  Future<bool> _establishWebSession() async {
    try {
      final loginPageRes = await _dio.get<String>(
        '/login',
        options: Options(
          headers: {'Accept': 'text/html,application/xhtml+xml,*/*'},
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (code) => code != null && code < 500,
        ),
      );
      final cookieJar = <String, String>{};
      if (!_isWeb) {
        _collectCookies(loginPageRes.headers['set-cookie'], cookieJar);
      }

      final html = loginPageRes.data ?? '';
      final csrf = RedmineFormSchemaParser.extractCsrfToken(html);
      if (csrf == null || csrf.isEmpty) return false;

      final postRes = await _dio.post<String>(
        '/login',
        data: {
          'utf8': '✓',
          'authenticity_token': csrf,
          'username': server.username.trim(),
          'password': server.password,
          'login': 'Login',
        },
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          headers: {
            'Accept': 'text/html,application/xhtml+xml,*/*',
            if (!_isWeb && cookieJar.isNotEmpty)
              'Cookie': _formatCookieHeader(cookieJar),
          },
          responseType: ResponseType.plain,
          followRedirects: _isWeb,
          validateStatus: (code) => code != null && code < 500,
        ),
      );

      final code = postRes.statusCode ?? 0;
      if (_isWeb) {
        return code == 200 &&
            !RedmineFormSchemaParser.isLoginPage(postRes.data ?? '');
      }

      _collectCookies(postRes.headers['set-cookie'], cookieJar);
      if (cookieJar.isEmpty) return false;

      if (code >= 300 && code < 400) {
        final loc = (postRes.headers.value('location') ?? '').toLowerCase();
        if (loc.contains('/login')) return false;
        _webSessionCookie = _formatCookieHeader(cookieJar);
        return true;
      }
      if (code == 200 &&
          !RedmineFormSchemaParser.isLoginPage(postRes.data ?? '')) {
        _webSessionCookie = _formatCookieHeader(cookieJar);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  static void _collectCookies(
    List<String>? setCookies,
    Map<String, String> jar,
  ) {
    if (setCookies == null) return;
    for (final raw in setCookies) {
      final firstPart = raw.split(';').first.trim();
      final eq = firstPart.indexOf('=');
      if (eq > 0) {
        final name = firstPart.substring(0, eq).trim();
        final value = firstPart.substring(eq + 1).trim();
        if (name.isNotEmpty) {
          jar[name] = value;
        }
      }
    }
  }

  static String _formatCookieHeader(Map<String, String> jar) =>
      jar.entries.map((e) => '${e.key}=${e.value}').join('; ');

  Future<ProjectFormSchema> _inferProjectSchemaFromIssues({
    required int projectId,
    int? trackerId,
  }) async {
    final collected = <dynamic>[];
    try {
      final qp = <String, dynamic>{
        'limit': 100,
        'status_id': '*',
        'sort': 'id:desc',
        'tracker_id': ?trackerId,
      };
      final res = await _dio.get<Map<String, dynamic>>(
        '/projects/$projectId/issues.json',
        queryParameters: qp,
      );
      collected.addAll((res.data?['issues'] as List?) ?? const []);

      // If tracker-filtered history is sparse, also merge project-wide history
      if (trackerId != null && collected.length < 15) {
        final allRes = await _dio.get<Map<String, dynamic>>(
          '/projects/$projectId/issues.json',
          queryParameters: {
            'limit': 100,
            'status_id': '*',
            'sort': 'id:desc',
          },
        );
        collected.addAll((allRes.data?['issues'] as List?) ?? const []);
      }
    } catch (_) {
      // Ignore network/permission failures gracefully
    }

    final cfs = _aggregateCustomFieldsFromIssueMaps(collected);
    return ProjectFormSchema(
      customFields: cfs,
      isAuthoritative: false,
    );
  }

  Future<RedmineIssuesPage> fetchIssues(
    IssueFilter filter, {
    int offset = 0,
    int limit = 25,
    int searchScanBatchSize = 100,
    int maxSearchScanBatches = 5,
  }) async {
    final baseQp = <String, dynamic>{
      'include': 'attachments',
      'sort': filter.sortParam,
    };
    if (filter.statusId.trim().isNotEmpty) {
      baseQp['status_id'] = filter.statusId.trim();
    }
    if (filter.trackerId != null) {
      baseQp['tracker_id'] = filter.trackerId;
    }
    if (filter.priorityId != null) {
      baseQp['priority_id'] = filter.priorityId;
    }
    if (filter.assignedToId != null && filter.assignedToId!.trim().isNotEmpty) {
      baseQp['assigned_to_id'] = filter.assignedToId!.trim();
    }
    if (filter.authorId != null && filter.authorId!.trim().isNotEmpty) {
      baseQp['author_id'] = filter.authorId!.trim();
    }
    filter.customFieldFilters.forEach((k, v) {
      final trimmed = v.trim();
      if (trimmed.isNotEmpty) {
        final key = k.startsWith('cf_') ? k : 'cf_$k';
        baseQp[key] = trimmed;
      }
    });
    if (filter.hasDateRangeFilter) {
      baseQp[filter.dateFilterField!.apiKey] = filter.dateRangeQueryValue!;
    }

    final path = filter.projectId != null
        ? '/projects/${filter.projectId}/issues.json'
        : '/issues.json';

    final search = filter.searchQuery.trim().toLowerCase();

    // Fast path: no client-side keyword search
    if (search.isEmpty) {
      final res = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: {
          ...baseQp,
          'limit': limit,
          'offset': offset,
        },
      );
      final rawList = ((res.data?['issues'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineIssue.fromJson)
          .toList();
      final seenIds = <int>{};
      final deduped = <RedmineIssue>[];
      for (final item in rawList) {
        if (seenIds.add(item.id)) deduped.add(item);
      }
      final serverTotal =
          (res.data?['total_count'] as num?)?.toInt() ?? (offset + rawList.length);
      final nextOffset = offset + rawList.length;
      final hasMore = rawList.isNotEmpty && nextOffset < serverTotal;

      return RedmineIssuesPage(
        issues: deduped,
        totalCount: serverTotal,
        serverTotalCount: serverTotal,
        offset: (res.data?['offset'] as num?)?.toInt() ?? offset,
        nextServerOffset: nextOffset,
        limit: (res.data?['limit'] as num?)?.toInt() ?? limit,
        hasMore: hasMore,
        isSearchFiltered: false,
      );
    }

    // Keyword search path: scan server pages in batches using the true server
    // offset cursor so we match #ID, subject, description, and custom fields
    // (such as Unit/Contractor) without duplicating rows or losing pagination.
    final matched = <RedmineIssue>[];
    final seenIds = <int>{};
    var cursor = offset;
    var serverTotal = 0;
    var batchesFetched = 0;

    bool matchesKeyword(RedmineIssue i) {
      return '#${i.id}'.contains(search) ||
          '${i.id}'.contains(search) ||
          i.subject.toLowerCase().contains(search) ||
          i.description.toLowerCase().contains(search) ||
          i.customFields.any((cf) => cf.value.toLowerCase().contains(search));
    }

    while (batchesFetched < maxSearchScanBatches && matched.length < limit) {
      final res = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: {
          ...baseQp,
          'limit': searchScanBatchSize,
          'offset': cursor,
        },
      );
      batchesFetched++;
      final rawList = ((res.data?['issues'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineIssue.fromJson)
          .toList();
      serverTotal = (res.data?['total_count'] as num?)?.toInt() ??
          (cursor + rawList.length);

      if (rawList.isEmpty) {
        cursor = serverTotal;
        break;
      }

      for (final item in rawList) {
        if (matchesKeyword(item) && seenIds.add(item.id)) {
          matched.add(item);
        }
      }

      cursor += rawList.length;
      if (cursor >= serverTotal || rawList.length < searchScanBatchSize) {
        break;
      }
    }

    final hasMore = cursor < serverTotal;
    return RedmineIssuesPage(
      issues: matched,
      totalCount: matched.length,
      serverTotalCount: serverTotal,
      offset: offset,
      nextServerOffset: cursor,
      limit: limit,
      hasMore: hasMore,
      isSearchFiltered: true,
    );
  }

  Future<MyIssuesSummary> fetchMyIssuesSummary({
    int? projectId,
    int? currentUserId,
    IssueDateFilterField? dateFilterField,
    String? dateFrom,
    String? dateTo,
  }) async {
    var resolvedUid = (currentUserId != null && currentUserId > 0)
        ? currentUserId
        : null;
    if (resolvedUid == null) {
      try {
        final userJson = await _requestOptionalJson('/users/current.json');
        final userMap = userJson?['user'];
        if (userMap is Map<String, dynamic>) {
          final parsed = (userMap['id'] as num?)?.toInt();
          if (parsed != null && parsed > 0) {
            resolvedUid = parsed;
          }
        }
      } catch (_) {
        // Fallback to 'me'
      }
    }

    final userParam = resolvedUid != null ? '$resolvedUid' : 'me';
    final path =
        projectId != null ? '/projects/$projectId/issues.json' : '/issues.json';
    final dateParam = buildRedmineDateRangeParam(dateFrom, dateTo);

    Future<int> fetchCount(String fieldKey, String statusId) async {
      final qp = <String, dynamic>{
        fieldKey: userParam,
        'status_id': statusId,
        'limit': 1,
      };
      if (dateFilterField != null && dateParam != null) {
        qp[dateFilterField.apiKey] = dateParam;
      }
      final res = await _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: qp,
      );
      return (res.data?['total_count'] as num?)?.toInt() ?? 0;
    }

    final counts = await Future.wait<int>([
      fetchCount('assigned_to_id', 'open'),
      fetchCount('assigned_to_id', 'closed'),
      fetchCount('author_id', 'open'),
      fetchCount('author_id', 'closed'),
    ]);

    return MyIssuesSummary(
      assignedOpen: counts[0],
      assignedClosed: counts[1],
      reportedOpen: counts[2],
      reportedClosed: counts[3],
      resolvedUserId: resolvedUid,
    );
  }

  Future<RedmineIssue> fetchIssueDetail(int issueId) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/issues/$issueId.json',
      queryParameters: {'include': 'attachments,journals,allowed_statuses'},
    );
    final issueMap = res.data?['issue'];
    if (issueMap is! Map<String, dynamic>) {
      throw Exception('Issue #$issueId not found');
    }
    return RedmineIssue.fromJson(issueMap);
  }

  /// Resolves web-aligned Edit / Delete / Add Notes permissions for a specific
  /// issue:
  /// 1. Attempts to fetch `/issues/{id}` HTML (auto-authenticating Basic Auth
  ///    web session when needed) and parses the exact action buttons, allowed
  ///    workflow statuses, and edit-time custom field schema.
  /// 2. If `currentUser?.admin == true`, always guarantees edit & delete rights.
  /// 3. Fallback when non-admin HTML probe is unavailable (e.g., API Key server
  ///    blocking HTML routes or offline): keeps Edit available (enforced
  ///    server-side with 403) and conservatively hides Delete.
  Future<IssuePermissions> fetchIssuePermissions(
    RedmineIssue issue, {
    RedmineUser? currentUser,
  }) async {
    final isAdmin = currentUser?.admin == true;

    try {
      final parsed = await _tryFetchHtmlIssuePermissions(issue.id);
      if (parsed != null) {
        final mergedStatuses = parsed.allowedStatuses.isNotEmpty
            ? parsed.allowedStatuses
            : issue.allowedStatuses;
        if (isAdmin) {
          return IssuePermissions(
            canEdit: true,
            canDelete: true,
            canAddNotes: true,
            isAuthoritative: true,
            allowedStatuses: mergedStatuses,
            editFormSchema: parsed.editFormSchema,
          );
        }
        return IssuePermissions(
          canEdit: parsed.canEdit,
          canDelete: parsed.canDelete,
          canAddNotes: parsed.canAddNotes,
          isAuthoritative: true,
          allowedStatuses: mergedStatuses,
          editFormSchema: parsed.editFormSchema,
        );
      }
    } catch (_) {
      // Fall through to admin / conservative fallback
    }

    if (isAdmin) {
      return IssuePermissions(
        canEdit: true,
        canDelete: true,
        canAddNotes: true,
        isAuthoritative: true,
        allowedStatuses: issue.allowedStatuses,
      );
    }

    return IssuePermissions(
      canEdit: true,
      canDelete: false,
      canAddNotes: true,
      isAuthoritative: false,
      allowedStatuses: issue.allowedStatuses,
    );
  }

  Future<IssuePermissions?> _tryFetchHtmlIssuePermissions(int issueId) async {
    final qp = <String, dynamic>{
      if (server.authType == ServerAuthType.apiKey &&
          server.apiKey.trim().isNotEmpty)
        'key': server.apiKey.trim(),
    };

    Future<Response<String>> requestPage() {
      final headers = <String, dynamic>{
        'Accept': 'text/html,application/xhtml+xml,*/*',
        if (!_isWeb && _webSessionCookie != null && _webSessionCookie!.isNotEmpty)
          'Cookie': _webSessionCookie!,
      };
      return _dio.get<String>(
        '/issues/$issueId',
        queryParameters: qp.isEmpty ? null : qp,
        options: Options(
          headers: headers,
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (code) => code != null && code < 500,
        ),
      );
    }

    var res = await requestPage();
    var body = res.data ?? '';

    final needsWebLogin = res.statusCode == 401 ||
        res.statusCode == 403 ||
        RedmineFormSchemaParser.isLoginPage(body);
    if (needsWebLogin &&
        server.authType == ServerAuthType.basic &&
        server.username.trim().isNotEmpty &&
        server.password.isNotEmpty) {
      final loggedIn = await _establishWebSession();
      if (loggedIn) {
        res = await requestPage();
        body = res.data ?? '';
      }
    }

    if (res.statusCode == 200 && body.isNotEmpty) {
      return RedmineFormSchemaParser.parseIssuePagePermissions(body, issueId);
    }
    return null;
  }

  Future<void> deleteIssue(int issueId) async {
    try {
      await _dio.delete<void>(
        '/issues/$issueId.json',
        options: Options(headers: {'Content-Type': 'application/json'}),
      );
    } on DioException catch (e) {
      final valErr = tryExtractRedmineValidationError(e);
      if (valErr != null) throw valErr;
      rethrow;
    }
  }

  Future<RedmineAttachment?> fetchAttachment(int attachmentId) async {
    final json = await _requestOptionalJson('/attachments/$attachmentId.json');
    final attMap = json?['attachment'];
    if (attMap is Map<String, dynamic>) {
      return RedmineAttachment.fromJson(attMap);
    }
    return null;
  }

  Future<List<RedmineIdName>> fetchProjectAssignees(int projectId) async {
    final byId = <int, RedmineIdName>{};
    var offset = 0;
    const limit = 100;

    for (var page = 0; page < 3; page++) {
      Map<String, dynamic>? json;
      try {
        json = await _requestOptionalJson(
          '/projects/$projectId/memberships.json?limit=$limit&offset=$offset',
        );
      } catch (_) {
        break;
      }
      if (json == null) break;

      final list = (json['memberships'] as List?) ?? const [];
      for (final raw in list.whereType<Map<String, dynamic>>()) {
        final target = (raw['user'] ?? raw['group']) as Map<String, dynamic>?;
        if (target == null) continue;
        final id = (target['id'] as num?)?.toInt() ?? 0;
        final name = (target['name'] as String?)?.trim() ?? '';
        if (id > 0 && name.isNotEmpty) {
          byId[id] = RedmineIdName(id: id, name: name);
        }
      }

      final total = (json['total_count'] as num?)?.toInt() ?? byId.length;
      offset += list.length;
      if (list.length < limit || offset >= total) break;
    }

    final result = byId.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return result;
  }

  Future<String?> fetchUserName(int userId) async {
    try {
      final json = await _requestOptionalJson('/users/$userId.json');
      final userMap = json?['user'];
      if (userMap is Map<String, dynamic>) {
        final name = RedmineUser.fromJson(userMap).displayName;
        if (name.isNotEmpty) return name;
      }
    } catch (_) {}
    return null;
  }

  /// Resolves an attachment URL or relative path into the request path for Dio.
  /// On Web (PWA), same-host absolute URLs are stripped back to relative paths
  /// so requests stay on `/redmine-proxy` with `X-Redmine-Target`.
  static String resolveAttachmentRequestPath(
    String urlOrPath, {
    required String normalizedBaseUrl,
    required bool isWeb,
  }) {
    final sanitized = urlOrPath.contains(' ')
        ? urlOrPath.replaceAll(' ', '%20')
        : urlOrPath;
    final trimmed = sanitized.trim();
    final base = normalizedBaseUrl.trim();
    if (!isWeb) {
      return trimmed.startsWith('http')
          ? trimmed
          : '$base${trimmed.startsWith('/') ? trimmed : '/$trimmed'}';
    }

    if (!trimmed.startsWith('http')) {
      return trimmed.startsWith('/') ? trimmed : '/$trimmed';
    }

    if (base.isNotEmpty && trimmed.startsWith(base)) {
      final rest = trimmed.substring(base.length);
      if (rest.isEmpty) return '/';
      if (rest.startsWith('/') || rest.startsWith('?')) {
        return rest.startsWith('/') ? rest : '/$rest';
      }
    }

    final targetUri = Uri.tryParse(trimmed);
    final baseUri = Uri.tryParse(base);
    if (targetUri != null &&
        baseUri != null &&
        targetUri.host.toLowerCase() == baseUri.host.toLowerCase()) {
      final basePath = baseUri.path.replaceAll(RegExp(r'/+$'), '');
      var relPath = targetUri.path;
      if (basePath.isNotEmpty &&
          (relPath == basePath || relPath.startsWith('$basePath/'))) {
        relPath = relPath.substring(basePath.length);
      }
      if (!relPath.startsWith('/')) {
        relPath = '/$relPath';
      }
      return targetUri.hasQuery ? '$relPath?${targetUri.query}' : relPath;
    }

    return trimmed;
  }

  String _resolveAttachmentRequestPath(String urlOrPath) =>
      resolveAttachmentRequestPath(
        urlOrPath,
        normalizedBaseUrl: server.normalizedBaseUrl,
        isWeb: kIsWeb,
      );

  Future<Uint8List> downloadAttachmentBytes(String urlOrPath) async {
    final resolved = _resolveAttachmentRequestPath(urlOrPath);
    final res = await _dio.get<List<int>>(
      resolved,
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(res.data ?? const []);
  }

  Future<UploadedFileToken> uploadBytes(
    Uint8List bytes,
    String filename, {
    void Function(int sent, int total)? onProgress,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/uploads.json',
      queryParameters: {'filename': filename},
      data: kIsWeb ? bytes : Stream.fromIterable([bytes]),
      onSendProgress: onProgress,
      options: Options(
        headers: {
          'Content-Type': 'application/octet-stream',
          if (!kIsWeb) Headers.contentLengthHeader: bytes.length,
        },
      ),
    );

    final upload = res.data?['upload'];
    final token = upload is Map<String, dynamic>
        ? (upload['token'] as String?) ?? ''
        : '';
    if (token.isEmpty) {
      throw Exception('Redmine /uploads.json did not return an upload token');
    }
    return UploadedFileToken(token: token, filename: filename);
  }

  Future<UploadedFileToken> uploadFile(
    String filePath,
    String filename, {
    void Function(int sent, int total)? onProgress,
  }) async {
    final bytes = await LocalFileStore.readBytes(filePath);
    return uploadBytes(bytes, filename, onProgress: onProgress);
  }

  /// Builds the exact Redmine JSON body supporting `field_format == "attachment"`
  /// custom fields via `{ "token": ... }` as well as general `uploads` array.
  static Map<String, dynamic> buildIssueMutationBody({
    required Map<String, dynamic> fields,
    List<UploadedFileToken> uploadedPhotos = const [],
    int? targetPhotoCfId,
  }) {
    final bodyFields = Map<String, dynamic>.from(fields);
    final customFields = ((bodyFields['custom_fields'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final extraUploads = ((bodyFields['uploads'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    if (uploadedPhotos.isNotEmpty) {
      var startExtraIdx = 0;
      if (targetPhotoCfId != null) {
        final primary = uploadedPhotos.first;
        customFields.removeWhere((cf) => cf['id'] == targetPhotoCfId);
        customFields.add({
          'id': targetPhotoCfId,
          'value': {
            'token': primary.token,
            'filename': primary.filename,
          },
        });
        startExtraIdx = 1;
      }

      for (var i = startExtraIdx; i < uploadedPhotos.length; i++) {
        final item = uploadedPhotos[i];
        extraUploads.add({
          'token': item.token,
          'filename': item.filename,
          'content_type': 'image/jpeg',
        });
      }
    }

    if (customFields.isNotEmpty) {
      bodyFields['custom_fields'] = customFields;
    }
    if (extraUploads.isNotEmpty) {
      bodyFields['uploads'] = extraUploads;
    }

    return {'issue': bodyFields};
  }

  Future<RedmineIssue> createIssue({
    required Map<String, dynamic> fields,
    List<UploadedFileToken> uploadedPhotos = const [],
    int? asFoundCfId,
  }) async {
    final body = buildIssueMutationBody(
      fields: fields,
      uploadedPhotos: uploadedPhotos,
      targetPhotoCfId: asFoundCfId,
    );
    final Response<Map<String, dynamic>> res;
    try {
      res = await _dio.post<Map<String, dynamic>>(
        '/issues.json',
        data: body,
        options: Options(headers: {'Content-Type': 'application/json'}),
      );
    } on DioException catch (e) {
      final valErr = tryExtractRedmineValidationError(e);
      if (valErr != null) throw valErr;
      rethrow;
    }
    final issueMap = res.data?['issue'];
    if (issueMap is! Map<String, dynamic>) {
      throw Exception('Issue created but response did not include issue data');
    }
    final created = RedmineIssue.fromJson(issueMap);
    if (uploadedPhotos.isEmpty) return created;

    if (asFoundCfId != null) {
      if (created.attachmentIdForCustomField(asFoundCfId) != null) {
        return created;
      }
      return _ensurePrimaryPhotoBound(
        issueId: created.id,
        primary: uploadedPhotos.first,
        targetPhotoCfId: asFoundCfId,
        previousCfAttachmentId: null,
        previousAttachmentCount: 0,
        initialDetail: created,
      );
    }

    if (created.attachments.isNotEmpty) return created;
    final latest = await fetchIssueDetail(created.id);
    if (latest.attachments.isEmpty) {
      throw Exception(
        '照片已上传临时文件，但 Redmine 未保存附件到问题 #${created.id}，请检查附件权限或文件大小限制',
      );
    }
    return latest;
  }

  Future<void> updateIssue({
    required int issueId,
    required Map<String, dynamic> fields,
    List<UploadedFileToken> uploadedPhotos = const [],
    int? closedCfId,
    int? targetPhotoCfId,
  }) async {
    final effectivePhotoCfId = targetPhotoCfId ?? closedCfId;
    int? previousCfAttachmentId;
    var previousAttachmentCount = 0;
    if (uploadedPhotos.isNotEmpty) {
      try {
        final prev = await fetchIssueDetail(issueId);
        previousAttachmentCount = prev.attachments.length;
        if (effectivePhotoCfId != null) {
          previousCfAttachmentId =
              prev.attachmentIdForCustomField(effectivePhotoCfId);
        }
      } catch (_) {
        // Proceed with update even if pre-fetch fails
      }
    }

    final body = buildIssueMutationBody(
      fields: fields,
      uploadedPhotos: uploadedPhotos,
      targetPhotoCfId: effectivePhotoCfId,
    );
    try {
      await _dio.put<void>(
        '/issues/$issueId.json',
        data: body,
        options: Options(headers: {'Content-Type': 'application/json'}),
      );
    } on DioException catch (e) {
      final valErr = tryExtractRedmineValidationError(e);
      if (valErr != null) throw valErr;
      rethrow;
    }

    if (uploadedPhotos.isEmpty) return;

    if (effectivePhotoCfId != null) {
      await _ensurePrimaryPhotoBound(
        issueId: issueId,
        primary: uploadedPhotos.first,
        targetPhotoCfId: effectivePhotoCfId,
        previousCfAttachmentId: previousCfAttachmentId,
        previousAttachmentCount: previousAttachmentCount,
      );
      return;
    }

    final latest = await fetchIssueDetail(issueId);
    final hasNewAtt = latest.attachments.length > previousAttachmentCount ||
        latest.attachments.any((a) => a.filename == uploadedPhotos.first.filename);
    if (!hasNewAtt) {
      throw Exception(
        '照片已上传临时文件，但 Redmine 未保存附件到问题 #$issueId，请检查附件权限或文件大小限制',
      );
    }
  }

  Future<RedmineIssue> _ensurePrimaryPhotoBound({
    required int issueId,
    required UploadedFileToken primary,
    required int targetPhotoCfId,
    required int? previousCfAttachmentId,
    required int previousAttachmentCount,
    RedmineIssue? initialDetail,
  }) async {
    bool isBoundToCf(RedmineIssue issue) {
      final id = issue.attachmentIdForCustomField(targetPhotoCfId);
      return id != null && id != previousCfAttachmentId;
    }

    bool isInRegularAttachments(RedmineIssue issue) =>
        issue.attachments.length > previousAttachmentCount ||
        issue.attachments.any((a) => a.filename == primary.filename);

    var latest = initialDetail ?? await fetchIssueDetail(issueId);
    if (isBoundToCf(latest)) return latest;

    if (initialDetail != null) {
      latest = await fetchIssueDetail(issueId);
      if (isBoundToCf(latest)) return latest;
    }

    // Retry #1: custom_field_values hash format
    await _dio.put<void>(
      '/issues/$issueId.json',
      data: {
        'issue': {
          'custom_field_values': {
            '$targetPhotoCfId': {
              'token': primary.token,
              'filename': primary.filename,
            },
          },
        },
      },
      options: Options(headers: {'Content-Type': 'application/json'}),
    );
    latest = await fetchIssueDetail(issueId);
    if (isBoundToCf(latest)) return latest;

    if (isInRegularAttachments(latest)) return latest;

    // Fallback #2: attach to standard issue uploads so the photo is never lost
    await _dio.put<void>(
      '/issues/$issueId.json',
      data: {
        'issue': {
          'uploads': [
            {
              'token': primary.token,
              'filename': primary.filename,
              'content_type': 'image/jpeg',
            },
          ],
        },
      },
      options: Options(headers: {'Content-Type': 'application/json'}),
    );
    latest = await fetchIssueDetail(issueId);
    if (isInRegularAttachments(latest)) return latest;

    throw Exception(
      '照片已上传临时文件，但 Redmine 未将其绑定到问题 #$issueId，请检查项目自定义字段或附件权限',
    );
  }

  Future<Map<String, dynamic>?> _requestOptionalJson(String path) async {
    try {
      final res = await _dio.get<Map<String, dynamic>>(path);
      return res.data;
    } on DioException catch (e) {
      if (e.response?.statusCode == 403 || e.response?.statusCode == 404) {
        return null;
      }
      rethrow;
    }
  }
}
