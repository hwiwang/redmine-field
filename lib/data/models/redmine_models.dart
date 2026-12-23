import 'dart:convert';
import 'dart:ui' show Offset;

enum ServerAuthType { apiKey, basic }

class StarterServerTemplate {
  final String name;
  final String baseUrl;
  final String description;

  const StarterServerTemplate({
    required this.name,
    required this.baseUrl,
    required this.description,
  });
}

const List<StarterServerTemplate> kStarterServerTemplates = [];

class ServerConnection {
  final String id;
  final String name;
  final String baseUrl;
  final ServerAuthType authType;
  final String apiKey;
  final String username;
  final String password;
  final bool allowUnsafeSsl;
  final bool isDefault;
  final int? lastProjectId;

  const ServerConnection({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.authType = ServerAuthType.apiKey,
    this.apiKey = '',
    this.username = '',
    this.password = '',
    this.allowUnsafeSsl = false,
    this.isDefault = false,
    this.lastProjectId,
  });

  String get normalizedBaseUrl => baseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  bool get hasCredentials {
    if (authType == ServerAuthType.apiKey) {
      return apiKey.trim().isNotEmpty;
    }
    return username.trim().isNotEmpty && password.isNotEmpty;
  }

  ServerConnection copyWith({
    String? id,
    String? name,
    String? baseUrl,
    ServerAuthType? authType,
    String? apiKey,
    String? username,
    String? password,
    bool? allowUnsafeSsl,
    bool? isDefault,
    int? lastProjectId,
  }) {
    return ServerConnection(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      authType: authType ?? this.authType,
      apiKey: apiKey ?? this.apiKey,
      username: username ?? this.username,
      password: password ?? this.password,
      allowUnsafeSsl: allowUnsafeSsl ?? this.allowUnsafeSsl,
      isDefault: isDefault ?? this.isDefault,
      lastProjectId: lastProjectId ?? this.lastProjectId,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'name': name,
        'base_url': normalizedBaseUrl,
        'auth_type': authType.name,
        'api_key': apiKey,
        'username': username,
        'password': password,
        'allow_unsafe_ssl': allowUnsafeSsl ? 1 : 0,
        'is_default': isDefault ? 1 : 0,
        'last_project_id': lastProjectId,
      };

  factory ServerConnection.fromDbMap(Map<String, dynamic> map) {
    return ServerConnection(
      id: map['id'] as String,
      name: map['name'] as String,
      baseUrl: map['base_url'] as String,
      authType: (map['auth_type'] as String?) == 'basic'
          ? ServerAuthType.basic
          : ServerAuthType.apiKey,
      apiKey: (map['api_key'] as String?) ?? '',
      username: (map['username'] as String?) ?? '',
      password: (map['password'] as String?) ?? '',
      allowUnsafeSsl: ((map['allow_unsafe_ssl'] as int?) ?? 0) == 1,
      isDefault: ((map['is_default'] as int?) ?? 0) == 1,
      lastProjectId: map['last_project_id'] as int?,
    );
  }
}

class RedmineIdName {
  final int id;
  final String name;

  const RedmineIdName({required this.id, required this.name});

  factory RedmineIdName.fromJson(Map<String, dynamic> json) => RedmineIdName(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

class RedmineUser {
  final int id;
  final String login;
  final String firstname;
  final String lastname;
  final String name;
  final bool admin;

  const RedmineUser({
    required this.id,
    required this.login,
    this.firstname = '',
    this.lastname = '',
    this.name = '',
    this.admin = false,
  });

  bool get isAuthenticated => id > 0 && login.trim().isNotEmpty;

  String get displayName {
    if (name.trim().isNotEmpty) return name.trim();
    final full = '$lastname$firstname'.trim();
    return full.isNotEmpty ? full : login;
  }

  factory RedmineUser.fromJson(Map<String, dynamic> json) => RedmineUser(
        id: (json['id'] as num?)?.toInt() ?? 0,
        login: (json['login'] as String?) ?? '',
        firstname: (json['firstname'] as String?) ?? '',
        lastname: (json['lastname'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        admin: (json['admin'] as bool?) ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'login': login,
        'firstname': firstname,
        'lastname': lastname,
        'name': name,
        'admin': admin,
      };
}

class RedmineProject {
  final int id;
  final String identifier;
  final String name;
  final List<RedmineIdName> trackers;
  final List<int> issueCustomFieldIds;
  final bool hasExplicitCustomFieldList;

  const RedmineProject({
    required this.id,
    required this.identifier,
    required this.name,
    this.trackers = const [],
    this.issueCustomFieldIds = const [],
    this.hasExplicitCustomFieldList = false,
  });

  factory RedmineProject.fromJson(Map<String, dynamic> json) {
    final rawTrackers = (json['trackers'] as List?) ?? const [];
    final rawCfs = (json['issue_custom_fields'] as List?) ?? const [];
    return RedmineProject(
      id: (json['id'] as num?)?.toInt() ?? 0,
      identifier: (json['identifier'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      trackers: rawTrackers
          .whereType<Map<String, dynamic>>()
          .map(RedmineIdName.fromJson)
          .toList(),
      issueCustomFieldIds: rawCfs
          .whereType<Map<String, dynamic>>()
          .map((e) => (e['id'] as num?)?.toInt() ?? 0)
          .where((id) => id > 0)
          .toList(),
      hasExplicitCustomFieldList: json.containsKey('issue_custom_fields'),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'identifier': identifier,
        'name': name,
        'trackers': trackers.map((t) => t.toJson()).toList(),
        if (hasExplicitCustomFieldList || issueCustomFieldIds.isNotEmpty)
          'issue_custom_fields':
              issueCustomFieldIds.map((id) => {'id': id, 'name': ''}).toList(),
      };
}

class RedmineTracker {
  final int id;
  final String name;

  const RedmineTracker({required this.id, required this.name});

  factory RedmineTracker.fromJson(Map<String, dynamic> json) => RedmineTracker(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

class RedmineStatus {
  final int id;
  final String name;
  final bool isClosed;

  const RedmineStatus({
    required this.id,
    required this.name,
    this.isClosed = false,
  });

  factory RedmineStatus.fromJson(Map<String, dynamic> json) => RedmineStatus(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] as String?) ?? '',
        isClosed: (json['is_closed'] as bool?) ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'is_closed': isClosed,
      };
}

class RedminePriority {
  final int id;
  final String name;
  final bool isDefault;

  const RedminePriority({
    required this.id,
    required this.name,
    this.isDefault = false,
  });

  factory RedminePriority.fromJson(Map<String, dynamic> json) => RedminePriority(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] as String?) ?? '',
        isDefault: (json['is_default'] as bool?) ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'is_default': isDefault,
      };
}

class RedmineCustomFieldPossibleValue {
  final String value;
  final String label;

  const RedmineCustomFieldPossibleValue({
    required this.value,
    required this.label,
  });

  factory RedmineCustomFieldPossibleValue.fromJson(dynamic json) {
    if (json is String) {
      return RedmineCustomFieldPossibleValue(value: json, label: json);
    }
    final map = json as Map<String, dynamic>;
    final v = (map['value'] ?? '').toString();
    final l = (map['label'] ?? v).toString();
    return RedmineCustomFieldPossibleValue(value: v, label: l);
  }

  Map<String, dynamic> toJson() => {'value': value, 'label': label};
}

class RedmineCustomFieldDef {
  final int id;
  final String name;
  final String fieldFormat;
  final bool multiple;
  final bool isRequired;
  final List<RedmineCustomFieldPossibleValue> possibleValues;
  final List<int> trackerIds;
  final bool allowCustomValue;

  const RedmineCustomFieldDef({
    required this.id,
    required this.name,
    required this.fieldFormat,
    this.multiple = false,
    this.isRequired = false,
    this.possibleValues = const [],
    this.trackerIds = const [],
    this.allowCustomValue = false,
  });

  bool get isAttachment => fieldFormat == 'attachment';

  bool get isList =>
      fieldFormat == 'list' ||
      fieldFormat == 'enumeration' ||
      possibleValues.isNotEmpty;

  RedmineCustomFieldDef copyWith({
    int? id,
    String? name,
    String? fieldFormat,
    bool? multiple,
    bool? isRequired,
    List<RedmineCustomFieldPossibleValue>? possibleValues,
    List<int>? trackerIds,
    bool? allowCustomValue,
  }) {
    return RedmineCustomFieldDef(
      id: id ?? this.id,
      name: name ?? this.name,
      fieldFormat: fieldFormat ?? this.fieldFormat,
      multiple: multiple ?? this.multiple,
      isRequired: isRequired ?? this.isRequired,
      possibleValues: possibleValues ?? this.possibleValues,
      trackerIds: trackerIds ?? this.trackerIds,
      allowCustomValue: allowCustomValue ?? this.allowCustomValue,
    );
  }

  factory RedmineCustomFieldDef.fromJson(Map<String, dynamic> json) {
    final rawValues = (json['possible_values'] as List?) ?? const [];
    final rawTrackers = (json['trackers'] as List?) ?? const [];
    return RedmineCustomFieldDef(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      fieldFormat: (json['field_format'] as String?) ?? 'string',
      multiple: (json['multiple'] as bool?) ?? false,
      isRequired: (json['is_required'] as bool?) ?? false,
      possibleValues:
          rawValues.map(RedmineCustomFieldPossibleValue.fromJson).toList(),
      trackerIds: rawTrackers
          .whereType<Map<String, dynamic>>()
          .map((t) => (t['id'] as num?)?.toInt() ?? 0)
          .where((id) => id > 0)
          .toList(),
      allowCustomValue: (json['allow_custom_value'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'field_format': fieldFormat,
        'multiple': multiple,
        'is_required': isRequired,
        'possible_values': possibleValues.map((v) => v.toJson()).toList(),
        'trackers': trackerIds.map((id) => {'id': id, 'name': ''}).toList(),
        if (allowCustomValue) 'allow_custom_value': true,
      };
}

class ProjectFormSchema {
  final List<RedmineCustomFieldDef> customFields;
  final Set<String> requiredCoreFields;
  final bool isAuthoritative;
  final List<String> inlineScripts;

  const ProjectFormSchema({
    this.customFields = const [],
    this.requiredCoreFields = const {},
    this.isAuthoritative = false,
    this.inlineScripts = const [],
  });

  bool get isEmpty =>
      customFields.isEmpty &&
      requiredCoreFields.isEmpty &&
      inlineScripts.isEmpty;

  factory ProjectFormSchema.fromJson(Map<String, dynamic> json) {
    return ProjectFormSchema(
      customFields: ((json['custom_fields'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineCustomFieldDef.fromJson)
          .toList(),
      requiredCoreFields: ((json['required_core_fields'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toSet(),
      isAuthoritative: (json['is_authoritative'] as bool?) ?? false,
      inlineScripts: ((json['inline_scripts'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.trim().isNotEmpty)
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'custom_fields': customFields.map((c) => c.toJson()).toList(),
        'required_core_fields': requiredCoreFields.toList()..sort(),
        'is_authoritative': isAuthoritative,
        if (inlineScripts.isNotEmpty) 'inline_scripts': inlineScripts,
      };
}

List<RedmineCustomFieldDef> mergeCustomFieldsWithSchema(
  List<RedmineCustomFieldDef> base,
  ProjectFormSchema? schema,
) {
  if (schema == null || schema.customFields.isEmpty) return base;

  final baseById = <int, RedmineCustomFieldDef>{
    for (final cf in base) cf.id: cf,
  };

  if (schema.isAuthoritative) {
    final result = <RedmineCustomFieldDef>[];
    final seenIds = <int>{};
    for (final sf in schema.customFields) {
      seenIds.add(sf.id);
      final bf = baseById[sf.id];
      final resolvedValues = sf.possibleValues.isNotEmpty
          ? sf.possibleValues
          : (bf?.possibleValues ?? const <RedmineCustomFieldPossibleValue>[]);
      final resolvedName = (sf.name.isEmpty || sf.name == 'cf_${sf.id}') &&
              bf != null &&
              bf.name.isNotEmpty
          ? bf.name
          : sf.name;
      result.add(
        sf.copyWith(
          name: resolvedName,
          isRequired: sf.isRequired || (bf?.isRequired ?? false),
          possibleValues: resolvedValues,
          allowCustomValue: false,
        ),
      );
    }
    // Preserve attachment CFs from base if the HTML form omitted them
    for (final bf in base) {
      if (bf.isAttachment && !seenIds.contains(bf.id)) {
        result.add(bf);
      }
    }
    return result;
  }

  // Fallback (non-authoritative historical aggregation): enrich base fields
  final schemaById = <int, RedmineCustomFieldDef>{
    for (final sf in schema.customFields) sf.id: sf,
  };
  final result = <RedmineCustomFieldDef>[];
  final seenIds = <int>{};

  for (final bf in base) {
    seenIds.add(bf.id);
    final sf = schemaById[bf.id];
    if (sf == null) {
      result.add(bf);
      continue;
    }
    final mergedValues = <RedmineCustomFieldPossibleValue>[];
    final seenVal = <String>{};
    for (final v in [...bf.possibleValues, ...sf.possibleValues]) {
      if (v.value.trim().isNotEmpty && seenVal.add(v.value)) {
        mergedValues.add(v);
      }
    }
    final useHistoryList =
        !bf.isAttachment &&
        (bf.allowCustomValue || bf.possibleValues.isEmpty) &&
        mergedValues.isNotEmpty;
    result.add(
      bf.copyWith(
        fieldFormat: useHistoryList ? 'list' : bf.fieldFormat,
        possibleValues: mergedValues,
        allowCustomValue:
            bf.allowCustomValue || (bf.possibleValues.isEmpty && sf.allowCustomValue),
      ),
    );
  }

  for (final sf in schema.customFields) {
    if (!seenIds.contains(sf.id)) {
      result.add(sf);
    }
  }
  return result;
}

class RedmineMetadata {
  final String? serverId;
  final RedmineUser? user;
  final List<RedmineProject> projects;
  final List<RedmineTracker> trackers;
  final List<RedmineStatus> statuses;
  final List<RedminePriority> priorities;
  final List<RedmineCustomFieldDef> customFields;
  final bool hasAuthoritativeCustomFields;

  const RedmineMetadata({
    this.serverId,
    this.user,
    this.projects = const [],
    this.trackers = const [],
    this.statuses = const [],
    this.priorities = const [],
    this.customFields = const [],
    this.hasAuthoritativeCustomFields = true,
  });

  RedmineMetadata copyWith({
    String? serverId,
    RedmineUser? user,
    List<RedmineProject>? projects,
    List<RedmineTracker>? trackers,
    List<RedmineStatus>? statuses,
    List<RedminePriority>? priorities,
    List<RedmineCustomFieldDef>? customFields,
    bool? hasAuthoritativeCustomFields,
  }) {
    return RedmineMetadata(
      serverId: serverId ?? this.serverId,
      user: user ?? this.user,
      projects: projects ?? this.projects,
      trackers: trackers ?? this.trackers,
      statuses: statuses ?? this.statuses,
      priorities: priorities ?? this.priorities,
      customFields: customFields ?? this.customFields,
      hasAuthoritativeCustomFields:
          hasAuthoritativeCustomFields ?? this.hasAuthoritativeCustomFields,
    );
  }

  List<RedmineCustomFieldDef> customFieldsForProjectAndTracker({
    int? projectId,
    int? trackerId,
  }) {
    final proj = projectId == null
        ? null
        : projects.cast<RedmineProject?>().firstWhere(
              (p) => p?.id == projectId,
              orElse: () => null,
            );

    Iterable<RedmineCustomFieldDef> result = customFields;
    if (proj != null &&
        (proj.hasExplicitCustomFieldList || proj.issueCustomFieldIds.isNotEmpty)) {
      final allowed = proj.issueCustomFieldIds.toSet();
      result = result.where((cf) => allowed.contains(cf.id));
    }
    if (trackerId != null) {
      result = result.where(
        (cf) => cf.trackerIds.isEmpty || cf.trackerIds.contains(trackerId),
      );
    }
    return result.toList();
  }

  List<RedmineTracker> trackersForProject(int? projectId) {
    if (projectId == null) return trackers;
    final proj = projects.cast<RedmineProject?>().firstWhere(
          (p) => p?.id == projectId,
          orElse: () => null,
        );
    if (proj == null || proj.trackers.isEmpty) return trackers;
    return proj.trackers
        .map((t) => RedmineTracker(id: t.id, name: t.name))
        .toList();
  }

  factory RedmineMetadata.fromJson(Map<String, dynamic> json) {
    return RedmineMetadata(
      serverId: json['serverId'] as String?,
      user: json['user'] is Map<String, dynamic>
          ? RedmineUser.fromJson(json['user'] as Map<String, dynamic>)
          : null,
      projects: ((json['projects'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineProject.fromJson)
          .toList(),
      trackers: ((json['trackers'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineTracker.fromJson)
          .toList(),
      statuses: ((json['statuses'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineStatus.fromJson)
          .toList(),
      priorities: ((json['priorities'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedminePriority.fromJson)
          .toList(),
      customFields: ((json['customFields'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineCustomFieldDef.fromJson)
          .toList(),
      hasAuthoritativeCustomFields:
          (json['hasAuthoritativeCustomFields'] as bool?) ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
        if (serverId != null) 'serverId': serverId,
        'user': user?.toJson(),
        'projects': projects.map((p) => p.toJson()).toList(),
        'trackers': trackers.map((t) => t.toJson()).toList(),
        'statuses': statuses.map((s) => s.toJson()).toList(),
        'priorities': priorities.map((p) => p.toJson()).toList(),
        'customFields': customFields.map((c) => c.toJson()).toList(),
        'hasAuthoritativeCustomFields': hasAuthoritativeCustomFields,
      };
}

class RedmineAttachment {
  final int id;
  final String filename;
  final int filesize;
  final String contentType;
  final String description;
  final String contentUrl;
  final String thumbnailUrl;
  final String createdOn;

  const RedmineAttachment({
    required this.id,
    required this.filename,
    this.filesize = 0,
    this.contentType = '',
    this.description = '',
    this.contentUrl = '',
    this.thumbnailUrl = '',
    this.createdOn = '',
  });

  bool get isImage {
    if (contentType.toLowerCase().startsWith('image/')) return true;
    final lower = filename.toLowerCase();
    return lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.bmp');
  }

  factory RedmineAttachment.fromJson(Map<String, dynamic> json) =>
      RedmineAttachment(
        id: (json['id'] as num?)?.toInt() ?? 0,
        filename: (json['filename'] as String?) ?? '',
        filesize: (json['filesize'] as num?)?.toInt() ?? 0,
        contentType: (json['content_type'] as String?) ?? '',
        description: (json['description'] as String?) ?? '',
        contentUrl: (json['content_url'] as String?) ?? '',
        thumbnailUrl: (json['thumbnail_url'] as String?) ?? '',
        createdOn: (json['created_on'] as String?) ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'filename': filename,
        'filesize': filesize,
        'content_type': contentType,
        'description': description,
        'content_url': contentUrl,
        'thumbnail_url': thumbnailUrl,
        'created_on': createdOn,
      };
}

class RedmineJournalDetail {
  final String property;
  final String name;
  final String? oldValue;
  final String? newValue;

  const RedmineJournalDetail({
    required this.property,
    required this.name,
    this.oldValue,
    this.newValue,
  });

  factory RedmineJournalDetail.fromJson(Map<String, dynamic> json) =>
      RedmineJournalDetail(
        property: (json['property'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        oldValue: json['old_value']?.toString(),
        newValue: json['new_value']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'property': property,
        'name': name,
        'old_value': oldValue,
        'new_value': newValue,
      };
}

class RedmineJournal {
  final int id;
  final String user;
  final String notes;
  final String createdOn;
  final List<RedmineJournalDetail> details;

  const RedmineJournal({
    required this.id,
    this.user = '',
    this.notes = '',
    this.createdOn = '',
    this.details = const [],
  });

  factory RedmineJournal.fromJson(Map<String, dynamic> json) {
    final userObj = json['user'] as Map<String, dynamic>?;
    return RedmineJournal(
      id: (json['id'] as num?)?.toInt() ?? 0,
      user: (userObj?['name'] as String?) ?? 'System',
      notes: (json['notes'] as String?) ?? '',
      createdOn: (json['created_on'] as String?) ?? '',
      details: ((json['details'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineJournalDetail.fromJson)
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'user': {'name': user},
        'notes': notes,
        'created_on': createdOn,
        'details': details.map((d) => d.toJson()).toList(),
      };
}

class RedmineIssueCustomFieldValue {
  final int id;
  final String name;
  final String value;
  final List<String> values;

  const RedmineIssueCustomFieldValue({
    required this.id,
    required this.name,
    required this.value,
    this.values = const [],
  });

  factory RedmineIssueCustomFieldValue.fromJson(Map<String, dynamic> json) {
    final raw = json['value'];
    if (raw is List) {
      final list = raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
      return RedmineIssueCustomFieldValue(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] as String?) ?? '',
        value: list.join(', '),
        values: list,
      );
    }
    final str = raw?.toString().trim() ?? '';
    return RedmineIssueCustomFieldValue(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? '',
      value: str,
      values: str.isEmpty ? const [] : [str],
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'value': values.length > 1 ? values : value,
      };
}

class RedmineIssue {
  final int id;
  final RedmineIdName project;
  final RedmineIdName tracker;
  final RedmineStatus status;
  final RedmineIdName priority;
  final RedmineIdName author;
  final RedmineIdName? assignedTo;
  final String subject;
  final String description;
  final String startDate;
  final String dueDate;
  final String createdOn;
  final String updatedOn;
  final String closedOn;
  final int doneRatio;
  final List<RedmineIssueCustomFieldValue> customFields;
  final List<RedmineAttachment> attachments;
  final List<RedmineJournal> journals;
  final List<RedmineIdName> allowedStatuses;

  const RedmineIssue({
    required this.id,
    required this.project,
    required this.tracker,
    required this.status,
    required this.priority,
    required this.author,
    this.assignedTo,
    required this.subject,
    this.description = '',
    this.startDate = '',
    this.dueDate = '',
    this.createdOn = '',
    this.updatedOn = '',
    this.closedOn = '',
    this.doneRatio = 0,
    this.customFields = const [],
    this.attachments = const [],
    this.journals = const [],
    this.allowedStatuses = const [],
  });

  String? customFieldValue(int cfId) {
    for (final cf in customFields) {
      if (cf.id == cfId && cf.value.trim().isNotEmpty) {
        return cf.value.trim();
      }
    }
    return null;
  }

  int? attachmentIdForCustomField(int cfId) {
    final val = customFieldValue(cfId);
    if (val == null) return null;
    return int.tryParse(val);
  }

  bool get isCompletedOrClosed =>
      status.isClosed ||
      RegExp(r'completed|closed|已关闭|已完成', caseSensitive: false)
          .hasMatch(status.name);

  /// Latest activity timestamp among [updatedOn], [attachments]' `createdOn`,
  /// and [journals]' `createdOn`. Guards against Redmine instances that do not
  /// refresh `issues.updated_on` when only attachments are appended.
  String get effectiveUpdatedOn {
    var bestRaw = updatedOn.trim();
    DateTime? bestDt =
        bestRaw.isNotEmpty ? DateTime.tryParse(bestRaw)?.toUtc() : null;

    void consider(String raw) {
      final candidate = raw.trim();
      if (candidate.isEmpty) return;
      final dt = DateTime.tryParse(candidate)?.toUtc();
      if (bestRaw.isEmpty) {
        bestRaw = candidate;
        bestDt = dt;
        return;
      }
      if (dt != null && bestDt != null) {
        if (dt.isAfter(bestDt!)) {
          bestRaw = candidate;
          bestDt = dt;
        }
      } else if (dt != null && bestDt == null) {
        bestRaw = candidate;
        bestDt = dt;
      } else if (dt == null &&
          bestDt == null &&
          candidate.compareTo(bestRaw) > 0) {
        bestRaw = candidate;
      }
    }

    for (final att in attachments) {
      consider(att.createdOn);
    }
    for (final j in journals) {
      consider(j.createdOn);
    }
    return bestRaw;
  }

  factory RedmineIssue.fromJson(Map<String, dynamic> json) {
    return RedmineIssue(
      id: (json['id'] as num?)?.toInt() ?? 0,
      project: json['project'] is Map<String, dynamic>
          ? RedmineIdName.fromJson(json['project'] as Map<String, dynamic>)
          : const RedmineIdName(id: 0, name: ''),
      tracker: json['tracker'] is Map<String, dynamic>
          ? RedmineIdName.fromJson(json['tracker'] as Map<String, dynamic>)
          : const RedmineIdName(id: 0, name: ''),
      status: json['status'] is Map<String, dynamic>
          ? RedmineStatus.fromJson(json['status'] as Map<String, dynamic>)
          : const RedmineStatus(id: 0, name: ''),
      priority: json['priority'] is Map<String, dynamic>
          ? RedmineIdName.fromJson(json['priority'] as Map<String, dynamic>)
          : const RedmineIdName(id: 0, name: ''),
      author: json['author'] is Map<String, dynamic>
          ? RedmineIdName.fromJson(json['author'] as Map<String, dynamic>)
          : const RedmineIdName(id: 0, name: ''),
      assignedTo: json['assigned_to'] is Map<String, dynamic>
          ? RedmineIdName.fromJson(json['assigned_to'] as Map<String, dynamic>)
          : null,
      subject: (json['subject'] as String?) ?? '',
      description: (json['description'] as String?) ?? '',
      startDate: (json['start_date'] as String?) ?? '',
      dueDate: (json['due_date'] as String?) ?? '',
      createdOn: (json['created_on'] as String?) ?? '',
      updatedOn: (json['updated_on'] as String?) ?? '',
      closedOn: (json['closed_on'] as String?) ?? '',
      doneRatio: (json['done_ratio'] as num?)?.toInt() ?? 0,
      customFields: ((json['custom_fields'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineIssueCustomFieldValue.fromJson)
          .toList(),
      attachments: ((json['attachments'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineAttachment.fromJson)
          .toList(),
      journals: ((json['journals'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineJournal.fromJson)
          .toList(),
      allowedStatuses: ((json['allowed_statuses'] as List?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(RedmineIdName.fromJson)
          .where((s) => s.id > 0)
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'project': project.toJson(),
        'tracker': tracker.toJson(),
        'status': status.toJson(),
        'priority': priority.toJson(),
        'author': author.toJson(),
        'assigned_to': assignedTo?.toJson(),
        'subject': subject,
        'description': description,
        'start_date': startDate,
        'due_date': dueDate,
        'created_on': createdOn,
        'updated_on': updatedOn,
        'closed_on': closedOn,
        'done_ratio': doneRatio,
        'custom_fields': customFields.map((c) => c.toJson()).toList(),
        'attachments': attachments.map((a) => a.toJson()).toList(),
        'journals': journals.map((j) => j.toJson()).toList(),
        if (allowedStatuses.isNotEmpty)
          'allowed_statuses': allowedStatuses.map((s) => s.toJson()).toList(),
      };
}

class IssuePermissions {
  final bool canEdit;
  final bool canDelete;
  final bool canAddNotes;
  final bool isAuthoritative;
  final List<RedmineIdName> allowedStatuses;
  final ProjectFormSchema? editFormSchema;
  final List<String> inlineScripts;

  const IssuePermissions({
    required this.canEdit,
    required this.canDelete,
    this.canAddNotes = false,
    this.isAuthoritative = false,
    this.allowedStatuses = const [],
    this.editFormSchema,
    this.inlineScripts = const [],
  });

  bool get canUpdate => canEdit || canAddNotes;
}

enum IssueSortField {
  id('id'),
  updatedOn('updated_on'),
  createdOn('created_on'),
  dueDate('due_date'),
  priority('priority');

  final String apiKey;
  const IssueSortField(this.apiKey);
}

enum IssueDateFilterField {
  updatedOn('updated_on'),
  createdOn('created_on'),
  dueDate('due_date');

  final String apiKey;
  const IssueDateFilterField(this.apiKey);
}

String? buildRedmineDateRangeParam(String? dateFrom, String? dateTo) {
  final from = (dateFrom ?? '').trim();
  final to = (dateTo ?? '').trim();
  if (from.isNotEmpty && to.isNotEmpty) {
    return '><$from|$to';
  }
  if (from.isNotEmpty) {
    return '>=$from';
  }
  if (to.isNotEmpty) {
    return '<=$to';
  }
  return null;
}

class IssueFilter {
  final int? projectId;
  final String statusId; // '*', 'open', 'closed', or numeric string
  final int? trackerId;
  final int? priorityId;
  final String? assignedToId; // 'me' or numeric string
  final String? authorId; // 'me' or numeric string
  final Map<String, String> customFieldFilters;
  final String searchQuery;
  final IssueSortField sortField;
  final bool sortDescending;
  final IssueDateFilterField? dateFilterField;
  final String? dateFrom;
  final String? dateTo;

  const IssueFilter({
    this.projectId,
    this.statusId = 'open',
    this.trackerId,
    this.priorityId,
    this.assignedToId,
    this.authorId,
    this.customFieldFilters = const {},
    this.searchQuery = '',
    this.sortField = IssueSortField.id,
    this.sortDescending = true,
    this.dateFilterField,
    this.dateFrom,
    this.dateTo,
  });

  String get sortParam =>
      sortDescending ? '${sortField.apiKey}:desc' : sortField.apiKey;

  bool get hasSearchQuery => searchQuery.trim().isNotEmpty;

  bool get hasCustomFieldFilters =>
      customFieldFilters.values.any((v) => v.trim().isNotEmpty);

  String? get dateRangeQueryValue =>
      buildRedmineDateRangeParam(dateFrom, dateTo);

  bool get hasDateRangeFilter =>
      dateFilterField != null && dateRangeQueryValue != null;

  bool get hasActiveFilters =>
      hasSearchQuery ||
      hasCustomFieldFilters ||
      hasDateRangeFilter ||
      trackerId != null ||
      priorityId != null;

  IssueFilter copyWith({
    int? projectId,
    bool clearProject = false,
    String? statusId,
    int? trackerId,
    bool clearTracker = false,
    int? priorityId,
    bool clearPriority = false,
    String? assignedToId,
    bool clearAssignedTo = false,
    String? authorId,
    bool clearAuthor = false,
    Map<String, String>? customFieldFilters,
    bool clearCustomFieldFilters = false,
    String? searchQuery,
    IssueSortField? sortField,
    bool? sortDescending,
    IssueDateFilterField? dateFilterField,
    String? dateFrom,
    String? dateTo,
    bool clearDateFilter = false,
  }) {
    return IssueFilter(
      projectId: clearProject ? null : (projectId ?? this.projectId),
      statusId: statusId ?? this.statusId,
      trackerId: clearTracker ? null : (trackerId ?? this.trackerId),
      priorityId: clearPriority ? null : (priorityId ?? this.priorityId),
      assignedToId:
          clearAssignedTo ? null : (assignedToId ?? this.assignedToId),
      authorId: clearAuthor ? null : (authorId ?? this.authorId),
      customFieldFilters: clearCustomFieldFilters
          ? const {}
          : (customFieldFilters ?? this.customFieldFilters),
      searchQuery: searchQuery ?? this.searchQuery,
      sortField: sortField ?? this.sortField,
      sortDescending: sortDescending ?? this.sortDescending,
      dateFilterField: clearDateFilter
          ? null
          : (dateFilterField ?? this.dateFilterField),
      dateFrom: clearDateFilter ? null : (dateFrom ?? this.dateFrom),
      dateTo: clearDateFilter ? null : (dateTo ?? this.dateTo),
    );
  }
}

/// Client-side fallback sorting for a complete single-page/fully-loaded list of
/// issues, guarding against Redmine instances or plugins that ignore REST `sort`.
List<RedmineIssue> sortIssuesLocally(
  List<RedmineIssue> issues, {
  required IssueSortField sortField,
  required bool sortDescending,
  List<RedminePriority> priorities = const [],
}) {
  if (issues.length <= 1) return List<RedmineIssue>.from(issues);

  final priorityRank = <int, int>{};
  for (var i = 0; i < priorities.length; i++) {
    priorityRank[priorities[i].id] = i;
  }

  int compareDates(String rawA, String rawB) {
    final a = rawA.trim();
    final b = rawB.trim();
    if (a.isEmpty && b.isEmpty) return 0;
    // Always keep missing dates at the end regardless of sort direction.
    if (a.isEmpty) return 1;
    if (b.isEmpty) return -1;
    final dtA = DateTime.tryParse(a);
    final dtB = DateTime.tryParse(b);
    final baseCmp = (dtA != null && dtB != null)
        ? dtA.toUtc().compareTo(dtB.toUtc())
        : a.compareTo(b);
    return sortDescending ? -baseCmp : baseCmp;
  }

  final sorted = List<RedmineIssue>.from(issues);
  sorted.sort((a, b) {
    int cmp;
    switch (sortField) {
      case IssueSortField.id:
        cmp = a.id.compareTo(b.id);
        return sortDescending ? -cmp : cmp;
      case IssueSortField.updatedOn:
        cmp = compareDates(a.effectiveUpdatedOn, b.effectiveUpdatedOn);
        break;
      case IssueSortField.createdOn:
        cmp = compareDates(a.createdOn, b.createdOn);
        break;
      case IssueSortField.dueDate:
        cmp = compareDates(a.dueDate, b.dueDate);
        break;
      case IssueSortField.priority:
        final rankA = priorityRank[a.priority.id] ?? a.priority.id;
        final rankB = priorityRank[b.priority.id] ?? b.priority.id;
        final baseCmp = rankA.compareTo(rankB);
        cmp = sortDescending ? -baseCmp : baseCmp;
        break;
    }
    if (cmp != 0) return cmp;
    final idCmp = a.id.compareTo(b.id);
    return sortDescending ? -idCmp : idCmp;
  });
  return sorted;
}

class MyIssuesSummary {
  final int assignedOpen;
  final int assignedClosed;
  final int reportedOpen;
  final int reportedClosed;
  final int? resolvedUserId;

  const MyIssuesSummary({
    this.assignedOpen = 0,
    this.assignedClosed = 0,
    this.reportedOpen = 0,
    this.reportedClosed = 0,
    this.resolvedUserId,
  });

  int get assignedTotal => assignedOpen + assignedClosed;
  int get reportedTotal => reportedOpen + reportedClosed;
}

enum OutboxDraftType { create, close }

enum OutboxStatus { pending, syncing, failed }

class OutboxDraft {
  final String id;
  final String serverId;
  final OutboxDraftType type;
  final int? issueId;
  final int projectId;
  final String projectName;
  final String summary;
  final Map<String, dynamic> payload;
  final List<String> photoPaths;
  final int? targetPhotoCfId;
  final Map<String, String> uploadedTokens; // localPath -> upload token
  final OutboxStatus status;
  final String? errorMessage;
  final int retryCount;
  final DateTime createdAt;
  final DateTime updatedAt;

  const OutboxDraft({
    required this.id,
    required this.serverId,
    required this.type,
    this.issueId,
    required this.projectId,
    this.projectName = '',
    required this.summary,
    required this.payload,
    this.photoPaths = const [],
    this.targetPhotoCfId,
    this.uploadedTokens = const {},
    this.status = OutboxStatus.pending,
    this.errorMessage,
    this.retryCount = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  OutboxDraft copyWith({
    OutboxStatus? status,
    String? errorMessage,
    bool clearError = false,
    int? retryCount,
    Map<String, String>? uploadedTokens,
    DateTime? updatedAt,
  }) {
    return OutboxDraft(
      id: id,
      serverId: serverId,
      type: type,
      issueId: issueId,
      projectId: projectId,
      projectName: projectName,
      summary: summary,
      payload: payload,
      photoPaths: photoPaths,
      targetPhotoCfId: targetPhotoCfId,
      uploadedTokens: uploadedTokens ?? this.uploadedTokens,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      retryCount: retryCount ?? this.retryCount,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'server_id': serverId,
        'draft_type': type.name,
        'issue_id': issueId,
        'project_id': projectId,
        'project_name': projectName,
        'summary': summary,
        'payload_json': jsonEncode(payload),
        'photo_paths_json': jsonEncode(photoPaths),
        'target_photo_cf_id': targetPhotoCfId,
        'uploaded_tokens_json': jsonEncode(uploadedTokens),
        'status': status.name,
        'error_message': errorMessage,
        'retry_count': retryCount,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  factory OutboxDraft.fromDbMap(Map<String, dynamic> map) {
    final tokensRaw = jsonDecode((map['uploaded_tokens_json'] as String?) ?? '{}')
        as Map<String, dynamic>;
    return OutboxDraft(
      id: map['id'] as String,
      serverId: map['server_id'] as String,
      type: (map['draft_type'] as String) == 'close'
          ? OutboxDraftType.close
          : OutboxDraftType.create,
      issueId: map['issue_id'] as int?,
      projectId: (map['project_id'] as int?) ?? 0,
      projectName: (map['project_name'] as String?) ?? '',
      summary: (map['summary'] as String?) ?? '',
      payload: jsonDecode(map['payload_json'] as String) as Map<String, dynamic>,
      photoPaths: (jsonDecode((map['photo_paths_json'] as String?) ?? '[]') as List)
          .map((e) => e.toString())
          .toList(),
      targetPhotoCfId: map['target_photo_cf_id'] as int?,
      uploadedTokens: tokensRaw.map((k, v) => MapEntry(k, v.toString())),
      status: OutboxStatus.values.firstWhere(
        (s) => s.name == (map['status'] as String?),
        orElse: () => OutboxStatus.pending,
      ),
      errorMessage: map['error_message'] as String?,
      retryCount: (map['retry_count'] as int?) ?? 0,
      createdAt: DateTime.tryParse((map['created_at'] as String?) ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse((map['updated_at'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

enum AnnotationTool { freehand, circle, rect, arrow }

class AnnotationStroke {
  final AnnotationTool tool;
  final List<Offset> points; // Normalized 0..1 coordinates relative to image size
  final int colorValue;
  final double strokeWidthFraction;

  const AnnotationStroke({
    required this.tool,
    required this.points,
    this.colorValue = 0xFFEF4444,
    this.strokeWidthFraction = 0.008,
  });
}

// === Dynamic Redmine Field Helpers ===

RedmineCustomFieldDef? findAsFoundPictureField(
  List<RedmineCustomFieldDef> cfs,
) {
  final attachments = cfs.where((cf) => cf.isAttachment).toList();
  if (attachments.isEmpty) return null;

  final asFoundRe = RegExp(
    r'as[\s_-]*found|before|整改前|缺失',
    caseSensitive: false,
  );
  for (final cf in attachments) {
    if (asFoundRe.hasMatch(cf.name)) return cf;
  }
  return attachments.first;
}

RedmineCustomFieldDef? findClosedPictureField(
  List<RedmineCustomFieldDef> cfs,
) {
  final attachments = cfs.where((cf) => cf.isAttachment).toList();
  if (attachments.isEmpty) return null;

  final closedRe = RegExp(
    r'closed|as[\s_-]*left|after|rectif|整改后|整改完成',
    caseSensitive: false,
  );
  for (final cf in attachments) {
    if (closedRe.hasMatch(cf.name)) return cf;
  }
  final asFound = findAsFoundPictureField(cfs);
  for (final cf in attachments) {
    if (asFound == null || cf.id != asFound.id) return cf;
  }
  return attachments.first;
}

RedmineStatus? findDefaultCloseStatus(List<RedmineStatus> statuses) {
  if (statuses.isEmpty) return null;
  final completedRe = RegExp(r'completed|待验证', caseSensitive: false);
  for (final s in statuses) {
    if (completedRe.hasMatch(s.name)) return s;
  }
  final closedRe = RegExp(r'^closed$|已关闭|完成', caseSensitive: false);
  for (final s in statuses) {
    if (closedRe.hasMatch(s.name.trim())) return s;
  }
  for (final s in statuses) {
    if (s.isClosed) return s;
  }
  return statuses.last;
}

List<String> extractInlineImageRefs(String? text) {
  if (text == null || text.isEmpty) return const [];
  final refs = <String>[];

  final htmlImg = RegExp(
    r'''<img\b[^>]*\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))''',
    caseSensitive: false,
  );
  for (final m in htmlImg.allMatches(text)) {
    final val = (m.group(1) ?? m.group(2) ?? m.group(3) ?? '').trim();
    if (val.isNotEmpty) refs.add(val);
  }

  final mdImg = RegExp(r'!\[[^\]]*\]\(([^)\s]+)(?:\s+"[^"]*")?\)');
  for (final m in mdImg.allMatches(text)) {
    final val = (m.group(1) ?? '').trim();
    if (val.isNotEmpty) refs.add(val);
  }

  final textileImg = RegExp(
    r'!(?:[<>={][^!]*?\})?([^\s!()<>"]+\.(?:jpe?g|png|gif|webp|bmp))!',
    caseSensitive: false,
  );
  for (final m in textileImg.allMatches(text)) {
    final val = (m.group(1) ?? '').trim();
    if (val.isNotEmpty) refs.add(val);
  }
  return refs;
}

List<RedmineAttachment> matchAttachmentsByRefs(
  List<String> refs,
  List<RedmineAttachment> attachments,
) {
  if (refs.isEmpty || attachments.isEmpty) return const [];
  final matched = <RedmineAttachment>[];
  final seenIds = <int>{};

  for (final rawRef in refs) {
    final clean = rawRef.split(RegExp(r'[?#]')).first.trim();
    if (clean.isEmpty) continue;

    final idMatch = RegExp(r'/attachments/(?:download/)?(\d+)(?:/|$)',
            caseSensitive: false)
        .firstMatch(clean);
    if (idMatch != null) {
      final targetId = int.tryParse(idMatch.group(1) ?? '');
      if (targetId != null) {
        final found = attachments.cast<RedmineAttachment?>().firstWhere(
              (a) => a?.id == targetId,
              orElse: () => null,
            );
        if (found != null && seenIds.add(found.id)) {
          matched.add(found);
          continue;
        }
      }
    }

    final base = clean.split(RegExp(r'[/\\]')).last.toLowerCase();
    String decodedBase = base;
    try {
      decodedBase = Uri.decodeComponent(base).toLowerCase();
    } catch (_) {}

    final byName = attachments.cast<RedmineAttachment?>().firstWhere(
          (a) =>
              a != null &&
              (a.filename.trim().toLowerCase() == base ||
                  a.filename.trim().toLowerCase() == decodedBase),
          orElse: () => null,
        );
    if (byName != null && seenIds.add(byName.id)) {
      matched.add(byName);
    }
  }
  return matched;
}

String stripHtmlToText(String? raw) {
  if (raw == null || raw.isEmpty) return '';
  var text = raw
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(r'</(?:p|div|li|tr|h[1-6])>', caseSensitive: false),
        '\n',
      )
      .replaceAll(RegExp(r'<img\b[^>]*>', caseSensitive: false), '')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");

  return text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .join('\n')
      .trim();
}
