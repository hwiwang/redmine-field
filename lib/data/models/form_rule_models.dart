import 'dart:convert';

/// Reference to a field by numeric ID or by name (case-insensitive fuzzy/exact match).
class FieldRef {
  final int? id;
  final String? name;

  const FieldRef({this.id, this.name});

  String get label => name ?? (id != null ? 'CF #$id' : '未知字段');

  bool matches({required int fieldId, required String fieldName}) {
    if (id != null && id == fieldId) return true;
    if (name != null && name!.trim().isNotEmpty) {
      final cleanRef = name!.trim().toLowerCase();
      final cleanTarget = fieldName.trim().toLowerCase();
      if (cleanRef == cleanTarget) return true;

      // Check if target is a bilingual or composite name separated by '/', '|', or brackets
      // e.g. "Sub System / 子系统", "Unit (单元)", "Sub System [PMMA]"
      final segments = cleanTarget
          .split(RegExp(r'[/|()（）\[\]]'))
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty);
      for (final seg in segments) {
        if (seg == cleanRef) return true;
      }
    }
    return false;
  }

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        if (name != null) 'name': name,
      };

  factory FieldRef.fromJson(Map<String, dynamic> json) {
    return FieldRef(
      id: (json['id'] as num?)?.toInt(),
      name: json['name'] as String?,
    );
  }

  @override
  String toString() => 'FieldRef(id: $id, name: $name)';
}

/// Rule for filtering target field dropdown options when a parent field value changes.
class CascadeFilterRule {
  final FieldRef parentField;
  final FieldRef targetField;
  final String filterMode; // 'prefix' or 'regex'
  final String prefixTemplate; // default '${parent}-'
  final bool clearOnParentChange;

  const CascadeFilterRule({
    required this.parentField,
    required this.targetField,
    this.filterMode = 'prefix',
    this.prefixTemplate = '\${parent}-',
    this.clearOnParentChange = true,
  });

  /// Evaluates whether a target option value should be kept given parent's value.
  bool matchesOption({
    required String parentValue,
    required String optionValue,
  }) {
    final pVal = parentValue.trim();
    final opt = optionValue.trim();
    if (opt.isEmpty) return true; // Keep empty/placeholder option
    if (pVal.isEmpty) return true; // If parent not selected, show all options

    if (filterMode == 'prefix') {
      final prefix = prefixTemplate.replaceAll('\${parent}', pVal);
      return opt.startsWith(prefix);
    } else if (filterMode == 'regex') {
      try {
        final regPattern = prefixTemplate.replaceAll('\${parent}', RegExp.escape(pVal));
        return RegExp(regPattern, caseSensitive: false).hasMatch(opt);
      } catch (_) {
        return true;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
        'parentField': parentField.toJson(),
        'targetField': targetField.toJson(),
        'filterMode': filterMode,
        'prefixTemplate': prefixTemplate,
        'clearOnParentChange': clearOnParentChange,
      };

  factory CascadeFilterRule.fromJson(Map<String, dynamic> json) {
    return CascadeFilterRule(
      parentField: FieldRef.fromJson(
        (json['parentField'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      targetField: FieldRef.fromJson(
        (json['targetField'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      filterMode: (json['filterMode'] as String?) ?? 'prefix',
      prefixTemplate: (json['prefixTemplate'] as String?) ?? '\${parent}-',
      clearOnParentChange: (json['clearOnParentChange'] as bool?) ?? true,
    );
  }
}

/// Rule for looking up and automatically setting a target field's value when a source field changes.
class LookupAutofillRule {
  final FieldRef sourceField;
  final FieldRef targetField;
  final Map<String, String> lookupMap;
  final bool makeTargetReadonly;

  const LookupAutofillRule({
    required this.sourceField,
    required this.targetField,
    required this.lookupMap,
    this.makeTargetReadonly = true,
  });

  String? lookup(String sourceValue) {
    final key = sourceValue.trim();
    if (key.isEmpty) return '';
    return lookupMap[key];
  }

  Map<String, dynamic> toJson() => {
        'sourceField': sourceField.toJson(),
        'targetField': targetField.toJson(),
        'makeTargetReadonly': makeTargetReadonly,
        'lookupMap': lookupMap,
      };

  factory LookupAutofillRule.fromJson(Map<String, dynamic> json) {
    final rawMap = (json['lookupMap'] as Map?) ?? const {};
    final map = <String, String>{};
    rawMap.forEach((k, v) {
      if (k != null && v != null) {
        map[k.toString().trim()] = v.toString();
      }
    });

    return LookupAutofillRule(
      sourceField: FieldRef.fromJson(
        (json['sourceField'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      targetField: FieldRef.fromJson(
        (json['targetField'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      lookupMap: map,
      makeTargetReadonly: (json['makeTargetReadonly'] as bool?) ?? true,
    );
  }
}

/// A complete bundle of form rules applicable to specific servers or projects.
class ProjectFormRuleSet {
  final String id;
  final String name;
  final String? description;
  final String? serverUrlPattern; // e.g. "pmma" or "redmine.ctci.com"
  final String? projectIdentifier; // e.g. "shssbr", empty = all projects on server
  final List<CascadeFilterRule> cascadeRules;
  final List<LookupAutofillRule> lookupRules;
  final String updatedAt;

  const ProjectFormRuleSet({
    required this.id,
    required this.name,
    this.description,
    this.serverUrlPattern,
    this.projectIdentifier,
    this.cascadeRules = const [],
    this.lookupRules = const [],
    this.updatedAt = '',
  });

  bool matchesServerAndProject({
    required String serverBaseUrl,
    String? currentProjectIdentifier,
  }) {
    if (serverUrlPattern != null && serverUrlPattern!.trim().isNotEmpty) {
      final pattern = serverUrlPattern!.trim().toLowerCase();
      if (!serverBaseUrl.toLowerCase().contains(pattern)) {
        return false;
      }
    }

    if (projectIdentifier != null && projectIdentifier!.trim().isNotEmpty) {
      if (currentProjectIdentifier == null ||
          currentProjectIdentifier.trim().toLowerCase() !=
              projectIdentifier!.trim().toLowerCase()) {
        return false;
      }
    }

    return true;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (description != null) 'description': description,
        if (serverUrlPattern != null) 'serverUrlPattern': serverUrlPattern,
        if (projectIdentifier != null) 'projectIdentifier': projectIdentifier,
        'cascadeRules': cascadeRules.map((e) => e.toJson()).toList(),
        'lookupRules': lookupRules.map((e) => e.toJson()).toList(),
        'updatedAt': updatedAt,
      };

  factory ProjectFormRuleSet.fromJson(Map<String, dynamic> json) {
    final cascades = ((json['cascadeRules'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => CascadeFilterRule.fromJson(e.cast<String, dynamic>()))
        .toList();

    final lookups = ((json['lookupRules'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => LookupAutofillRule.fromJson(e.cast<String, dynamic>()))
        .toList();

    return ProjectFormRuleSet(
      id: (json['id'] as String?) ?? 'rule_${DateTime.now().millisecondsSinceEpoch}',
      name: (json['name'] as String?) ?? 'Custom Form Rules',
      description: json['description'] as String?,
      serverUrlPattern: json['serverUrlPattern'] as String?,
      projectIdentifier: json['projectIdentifier'] as String?,
      cascadeRules: cascades,
      lookupRules: lookups,
      updatedAt: (json['updatedAt'] as String?) ?? DateTime.now().toIso8601String(),
    );
  }

  static List<ProjectFormRuleSet> parseRuleSets(String jsonString) {
    final decoded = jsonDecode(jsonString);
    if (decoded is List) {
      return decoded
          .whereType<Map>()
          .map((e) => ProjectFormRuleSet.fromJson(e.cast<String, dynamic>()))
          .toList();
    } else if (decoded is Map<String, dynamic>) {
      // Check if it's a wrapper object like { "rules": [...] }
      if (decoded['rules'] is List) {
        return (decoded['rules'] as List)
            .whereType<Map>()
            .map((e) => ProjectFormRuleSet.fromJson(e.cast<String, dynamic>()))
            .toList();
      }
      return [ProjectFormRuleSet.fromJson(decoded)];
    }
    return const [];
  }
}
