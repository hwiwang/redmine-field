import 'dart:convert';
import 'package:dio/dio.dart';
import '../data/models/redmine_models.dart';
import '../l10n/app_localizations.dart';

class RedmineValidationException implements Exception {
  final int statusCode;
  final List<String> errors;

  const RedmineValidationException({
    this.statusCode = 422,
    required this.errors,
  });

  String get formattedMessage =>
      errors.isEmpty ? 'HTTP $statusCode' : errors.join('\n');

  @override
  String toString() => formattedMessage;
}

List<String> _parseErrorsPayload(dynamic data) {
  dynamic decoded = data;
  if (decoded is String) {
    final trimmed = decoded.trim();
    if (trimmed.isEmpty) return const [];
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return [trimmed];
    }
  }
  if (decoded is Map) {
    final rawErrors = decoded['errors'];
    if (rawErrors is List) {
      return rawErrors
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    if (rawErrors != null && rawErrors.toString().trim().isNotEmpty) {
      return [rawErrors.toString().trim()];
    }
    final message = decoded['message'];
    if (message != null && message.toString().trim().isNotEmpty) {
      return [message.toString().trim()];
    }
  }
  return const [];
}

RedmineValidationException? tryExtractRedmineValidationError(Object error) {
  if (error is RedmineValidationException) return error;
  if (error is DioException && error.response?.statusCode == 422) {
    final parsed = _parseErrorsPayload(error.response?.data);
    return RedmineValidationException(
      statusCode: 422,
      errors: parsed.isNotEmpty
          ? parsed
          : [error.response?.statusMessage ?? 'Unprocessable Entity (422)'],
    );
  }
  return null;
}

bool isRedmineForbiddenError(Object error) =>
    error is DioException && error.response?.statusCode == 403;

bool isRedmineNotFoundError(Object error) =>
    error is DioException && error.response?.statusCode == 404;

String formatRedmineErrorMessage(Object error, AppStrings s) {
  final valErr = tryExtractRedmineValidationError(error);
  if (valErr != null) return valErr.formattedMessage;

  if (error is DioException) {
    final code = error.response?.statusCode;
    if (code == 401) return s.errUnauthorized;
    if (code == 403) return s.errForbidden;
    if (code == 404) return s.errNotFound;
    if (code != null && code >= 400) return s.errServerStatus(code);
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return s.errTimeout;
      case DioExceptionType.connectionError:
        return s.errConnection;
      default:
        break;
    }
    final msg = (error.message ?? '').trim();
    if (msg.isNotEmpty) return msg;
  }

  final raw = error.toString().trim();
  if (raw.startsWith('Exception: ')) {
    return raw.substring('Exception: '.length).trim();
  }
  return raw;
}

class LearnedRequiredFields {
  final Set<int> customFieldIds;
  final Set<String> coreFields;

  const LearnedRequiredFields({
    this.customFieldIds = const {},
    this.coreFields = const {},
  });

  bool get isEmpty => customFieldIds.isEmpty && coreFields.isEmpty;

  LearnedRequiredFields merge(LearnedRequiredFields other) {
    return LearnedRequiredFields(
      customFieldIds: {...customFieldIds, ...other.customFieldIds},
      coreFields: {...coreFields, ...other.coreFields},
    );
  }

  Map<String, dynamic> toJson() => {
        'custom_field_ids': customFieldIds.toList()..sort(),
        'core_fields': coreFields.toList()..sort(),
      };

  factory LearnedRequiredFields.fromJson(Map<String, dynamic> json) {
    final rawCfIds = (json['custom_field_ids'] as List?) ?? const [];
    final rawCore = (json['core_fields'] as List?) ?? const [];
    return LearnedRequiredFields(
      customFieldIds: rawCfIds
          .map((e) => int.tryParse(e.toString()) ?? 0)
          .where((id) => id > 0)
          .toSet(),
      coreFields: rawCore
          .map((e) => e.toString().trim())
          .where((k) => k.isNotEmpty)
          .toSet(),
    );
  }
}

final RegExp _blankRequiredErrorRe = RegExp(
  r"cannot be blank|can't be blank|不能为空|不能為空|不得为空|不得為空|必填|is required|must not be blank",
  caseSensitive: false,
);

LearnedRequiredFields extractRequiredFieldsFromErrors(
  List<String> errors,
  List<RedmineCustomFieldDef> scopedCfs,
) {
  final cfIds = <int>{};
  final core = <String>{};

  final sortedCfs = List<RedmineCustomFieldDef>.from(scopedCfs)
    ..sort((a, b) => b.name.length.compareTo(a.name.length));

  for (final rawLine in errors) {
    final line = rawLine.trim();
    if (line.isEmpty || !_blankRequiredErrorRe.hasMatch(line)) continue;
    final lower = line.toLowerCase();

    var matchedCf = false;
    for (final cf in sortedCfs) {
      final cfName = cf.name.trim().toLowerCase();
      if (cfName.isEmpty) continue;
      if (lower.startsWith(cfName) || lower.contains(cfName)) {
        cfIds.add(cf.id);
        matchedCf = true;
        break;
      }
    }
    if (matchedCf) continue;

    if (RegExp(r'指派给|指派給|assignee|assigned[\s_]*to', caseSensitive: false)
        .hasMatch(line)) {
      core.add('assigned_to_id');
    } else if (RegExp(r'计划完成|計畫完成|完成日期|due[\s_]*date', caseSensitive: false)
        .hasMatch(line)) {
      core.add('due_date');
    } else if (RegExp(r'^描述\b|^說明\b|^说明\b|description', caseSensitive: false)
        .hasMatch(line)) {
      core.add('description');
    } else if (RegExp(r'优先级|優先級|priority', caseSensitive: false)
        .hasMatch(line)) {
      core.add('priority_id');
    } else if (RegExp(r'跟踪|追蹤|tracker', caseSensitive: false)
        .hasMatch(line)) {
      core.add('tracker_id');
    } else if (RegExp(r'主题|主題|subject', caseSensitive: false).hasMatch(line)) {
      core.add('subject');
    }
  }

  return LearnedRequiredFields(customFieldIds: cfIds, coreFields: core);
}
