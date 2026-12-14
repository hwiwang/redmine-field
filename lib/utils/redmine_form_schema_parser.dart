import '../data/models/redmine_models.dart';
import '../services/site_script/site_script_extractor.dart';

class RedmineFormSchemaParser {
  static bool isLoginPage(String html) {
    if (html.isEmpty) return false;
    final hasIssueForm = RegExp(
      r'id\s*=\s*["\x27]issue-form["\x27]|issue_custom_field_values_\d+',
      caseSensitive: false,
    ).hasMatch(html);
    if (hasIssueForm) return false;

    final hasLoginForm = RegExp(
      r'<form\b[^>]*action\s*=\s*["\x27][^"\x27]*/login(?:[/?#"\x27]|$)',
      caseSensitive: false,
    ).hasMatch(html);
    final hasLoginInputs = RegExp(
          r'name\s*=\s*["\x27]username["\x27]',
          caseSensitive: false,
        ).hasMatch(html) &&
        RegExp(
          r'name\s*=\s*["\x27]password["\x27]',
          caseSensitive: false,
        ).hasMatch(html);
    return hasLoginForm || hasLoginInputs;
  }

  static String? extractCsrfToken(String html) {
    final inputPatterns = [
      RegExp(
        r'<input\b[^>]*\bname\s*=\s*["\x27]authenticity_token["\x27][^>]*\bvalue\s*=\s*["\x27]([^"\x27]+)["\x27]',
        caseSensitive: false,
      ),
      RegExp(
        r'<input\b[^>]*\bvalue\s*=\s*["\x27]([^"\x27]+)["\x27][^>]*\bname\s*=\s*["\x27]authenticity_token["\x27]',
        caseSensitive: false,
      ),
      RegExp(
        r'<meta\b[^>]*\bname\s*=\s*["\x27]csrf-token["\x27][^>]*\bcontent\s*=\s*["\x27]([^"\x27]+)["\x27]',
        caseSensitive: false,
      ),
      RegExp(
        r'<meta\b[^>]*\bcontent\s*=\s*["\x27]([^"\x27]+)["\x27][^>]*\bname\s*=\s*["\x27]csrf-token["\x27]',
        caseSensitive: false,
      ),
    ];
    for (final pattern in inputPatterns) {
      final m = pattern.firstMatch(html);
      if (m != null) {
        final token = decodeHtmlEntities((m.group(1) ?? '').trim());
        if (token.isNotEmpty) return token;
      }
    }
    return null;
  }

  static List<String> extractInlineScripts(String html) =>
      SiteScriptExtractor.extractInlineScripts(html);

  static ProjectFormSchema? parseNewIssueForm(String html) {
    if (html.trim().isEmpty || isLoginPage(html)) return null;

    final hasIssueMarkers = RegExp(
      r'id\s*=\s*["\x27]issue-form["\x27]|issue_custom_field_values_\d+|issue\[custom_field_values\]',
      caseSensitive: false,
    ).hasMatch(html);
    if (!hasIssueMarkers) return null;

    // 1. Parse all <label for="..."> tags to get field names & required flags
    final cfLabels = <int, _LabelMeta>{};
    final requiredCoreFields = <String>{};
    const coreLabelMap = <String, String>{
      'issue_assigned_to_id': 'assigned_to_id',
      'issue_due_date': 'due_date',
      'issue_description': 'description',
      'issue_start_date': 'start_date',
      'issue_category_id': 'category_id',
      'issue_fixed_version_id': 'fixed_version_id',
    };

    final labelRe = RegExp(
      r'<label\b([^>]*)>([\s\S]*?)</label>',
      caseSensitive: false,
    );
    for (final m in labelRe.allMatches(html)) {
      final attrs = m.group(1) ?? '';
      final inner = m.group(2) ?? '';
      final forAttr = _extractAttr(attrs, 'for')?.trim() ?? '';
      if (forAttr.isEmpty) continue;

      final hasRequired = _hasRequiredMarker(inner);
      final cfIdMatch = RegExp(
        r'^issue_custom_field_values_(\d+)$',
        caseSensitive: false,
      ).firstMatch(forAttr);
      if (cfIdMatch != null) {
        final cfId = int.tryParse(cfIdMatch.group(1) ?? '');
        if (cfId != null && cfId > 0) {
          cfLabels[cfId] = _LabelMeta(
            name: _cleanLabelText(inner),
            isRequired: hasRequired,
            position: m.start,
          );
        }
        continue;
      }

      final coreKey = coreLabelMap[forAttr.toLowerCase()];
      if (coreKey != null && hasRequired) {
        requiredCoreFields.add(coreKey);
      }
    }

    // Track fields by ID in document order
    final parsedFields = <int, _MutableFieldSpec>{};

    _MutableFieldSpec ensureField(int cfId, int position) {
      return parsedFields.putIfAbsent(
        cfId,
        () {
          final lbl = cfLabels[cfId];
          return _MutableFieldSpec(
            id: cfId,
            name: lbl?.name ?? '',
            isRequired: lbl?.isRequired ?? false,
            position: lbl?.position ?? position,
          );
        },
      );
    }

    // 2. Parse <select> custom fields
    final selectRe = RegExp(
      r'<select\b([^>]*)>([\s\S]*?)</select>',
      caseSensitive: false,
    );
    final optionRe = RegExp(
      r'<option\b([^>]*)>([\s\S]*?)</option>',
      caseSensitive: false,
    );
    for (final m in selectRe.allMatches(html)) {
      final attrs = m.group(1) ?? '';
      final body = m.group(2) ?? '';
      final cfId = _extractCustomFieldId(attrs);
      if (cfId == null) continue;

      final spec = ensureField(cfId, m.start);
      final cssClass = (_extractAttr(attrs, 'class') ?? '').toLowerCase();
      if (cssClass.contains('enumeration_cf')) {
        spec.fieldFormat = 'enumeration';
      } else if (cssClass.contains('user_cf')) {
        spec.fieldFormat = 'user';
      } else if (cssClass.contains('version_cf')) {
        spec.fieldFormat = 'version';
      } else if (cssClass.contains('bool_cf')) {
        spec.fieldFormat = 'bool';
      } else {
        spec.fieldFormat = 'list';
      }
      if (_hasBooleanAttr(attrs, 'multiple')) {
        spec.multiple = true;
      }
      if (_hasBooleanAttr(attrs, 'required')) {
        spec.isRequired = true;
      }

      final seenValues = <String>{};
      for (final opt in optionRe.allMatches(body)) {
        final optAttrs = opt.group(1) ?? '';
        final rawText = _stripTags(opt.group(2) ?? '').trim();
        final rawVal = _extractAttr(optAttrs, 'value');
        final val = decodeHtmlEntities((rawVal ?? rawText).trim());
        if (val.isEmpty) continue;
        final label = decodeHtmlEntities(rawText).trim();
        if (seenValues.add(val)) {
          spec.possibleValues.add(
            RedmineCustomFieldPossibleValue(
              value: val,
              label: label.isEmpty ? val : label,
            ),
          );
        }
      }
    }

    // 3. Parse <textarea> custom fields
    final textareaRe = RegExp(
      r'<textarea\b([^>]*)>',
      caseSensitive: false,
    );
    for (final m in textareaRe.allMatches(html)) {
      final attrs = m.group(1) ?? '';
      final cfId = _extractCustomFieldId(attrs);
      if (cfId == null) continue;
      final spec = ensureField(cfId, m.start);
      spec.fieldFormat ??= 'text';
      if (_hasBooleanAttr(attrs, 'required')) {
        spec.isRequired = true;
      }
    }

    // 4. Parse <input> custom fields (skip type="hidden")
    final inputRe = RegExp(
      r'<input\b([^>]*)>',
      caseSensitive: false,
    );
    for (final m in inputRe.allMatches(html)) {
      final attrs = m.group(1) ?? '';
      final type = (_extractAttr(attrs, 'type') ?? 'text').toLowerCase().trim();
      if (type == 'hidden') continue;

      final cfId = _extractCustomFieldId(attrs);
      if (cfId == null) continue;

      final spec = ensureField(cfId, m.start);
      final cssClass = (_extractAttr(attrs, 'class') ?? '').toLowerCase();
      if (_hasBooleanAttr(attrs, 'required')) {
        spec.isRequired = true;
      }

      if (type == 'file' ||
          cssClass.contains('attachment_cf') ||
          cssClass.contains('file_selector')) {
        spec.fieldFormat = 'attachment';
      } else if (type == 'radio' || type == 'checkbox') {
        final val = decodeHtmlEntities((_extractAttr(attrs, 'value') ?? '').trim());
        final nameAttr = _extractAttr(attrs, 'name') ?? '';
        final isMultiList =
            type == 'radio' || nameAttr.endsWith('[]') || cssClass.contains('list_cf');
        if (isMultiList) {
          spec.fieldFormat ??= 'list';
          if (type == 'checkbox') spec.multiple = true;
          if (val.isNotEmpty &&
              !spec.possibleValues.any((pv) => pv.value == val)) {
            spec.possibleValues.add(
              RedmineCustomFieldPossibleValue(value: val, label: val),
            );
          }
        } else {
          spec.fieldFormat ??= 'bool';
        }
      } else if (type == 'date' || cssClass.contains('date_cf')) {
        spec.fieldFormat ??= 'date';
      } else if (cssClass.contains('int_cf')) {
        spec.fieldFormat ??= 'int';
      } else if (cssClass.contains('float_cf')) {
        spec.fieldFormat ??= 'float';
      } else {
        spec.fieldFormat ??= 'string';
      }
    }

    // 5. Fallback for attachment custom fields rendered via span/p wrapper
    final attWrapperRe = RegExp(
      r'id\s*=\s*["\x27]issue_custom_field_values_(\d+)_attachments["\x27]',
      caseSensitive: false,
    );
    for (final m in attWrapperRe.allMatches(html)) {
      final cfId = int.tryParse(m.group(1) ?? '');
      if (cfId == null || cfId <= 0) continue;
      final spec = ensureField(cfId, m.start);
      spec.fieldFormat = 'attachment';
    }

    // Also inspect enclosing <p> blocks for unlabeled radio/checkbox groups
    final pRe = RegExp(r'<p\b[^>]*>([\s\S]*?)</p>', caseSensitive: false);
    for (final m in pRe.allMatches(html)) {
      final block = m.group(1) ?? '';
      final cfIdMatch = RegExp(
        r'issue(?:_custom_field_values_|\[custom_field_values\]\[)(\d+)',
        caseSensitive: false,
      ).firstMatch(block);
      if (cfIdMatch == null) continue;
      final cfId = int.tryParse(cfIdMatch.group(1) ?? '');
      if (cfId == null || !parsedFields.containsKey(cfId)) continue;
      final spec = parsedFields[cfId]!;
      final innerLabel = labelRe.firstMatch(block);
      if (innerLabel != null) {
        final inner = innerLabel.group(2) ?? '';
        if (_hasRequiredMarker(inner)) {
          spec.isRequired = true;
        }
        if (spec.name.isEmpty) {
          spec.name = _cleanLabelText(inner);
        }
      }
    }

    // Include any label-only attachment CFs (e.g. plugins)
    for (final entry in cfLabels.entries) {
      if (!parsedFields.containsKey(entry.key)) {
        final looksLikePic = RegExp(
          r'picture|photo|image|附件|照片',
          caseSensitive: false,
        ).hasMatch(entry.value.name);
        if (looksLikePic) {
          parsedFields[entry.key] = _MutableFieldSpec(
            id: entry.key,
            name: entry.value.name,
            isRequired: entry.value.isRequired,
            position: entry.value.position,
            fieldFormat: 'attachment',
          );
        }
      }
    }

    final scripts = extractInlineScripts(html);
    if (parsedFields.isEmpty && requiredCoreFields.isEmpty && scripts.isEmpty) {
      return null;
    }

    final sorted = parsedFields.values.toList()
      ..sort((a, b) => a.position.compareTo(b.position));

    final defs = sorted.map((spec) {
      var format = spec.fieldFormat ?? 'string';
      if (format == 'string' &&
          RegExp(r'picture|photo|image|附件|照片', caseSensitive: false)
              .hasMatch(spec.name)) {
        format = 'attachment';
      }
      return RedmineCustomFieldDef(
        id: spec.id,
        name: spec.name.isEmpty ? 'cf_${spec.id}' : spec.name,
        fieldFormat: format,
        multiple: spec.multiple,
        isRequired: spec.isRequired,
        possibleValues: List.unmodifiable(spec.possibleValues),
        allowCustomValue: false,
      );
    }).toList();

    return ProjectFormSchema(
      customFields: defs,
      requiredCoreFields: requiredCoreFields,
      isAuthoritative: true,
      inlineScripts: scripts,
    );
  }

  /// Parses Redmine's `/issues/{issueId}` HTML page to mirror the exact
  /// web-rendered Edit / Delete / Add Notes permissions, workflow-allowed
  /// statuses, and edit-time custom field schema.
  static IssuePermissions? parseIssuePagePermissions(String html, int issueId) {
    if (html.trim().isEmpty || isLoginPage(html) || issueId <= 0) return null;

    final issuePageMarker = RegExp(
      '\\bissue-$issueId\\b|/issues/$issueId(?:[/"\'?#\\s>]|\\\$)|<div\\b[^>]*class\\s*=\\s*["\'][^"\']*\\bissue\\b|id\\s*=\\s*["\']issue-form["\']',
      caseSensitive: false,
    );
    if (!issuePageMarker.hasMatch(html)) return null;

    final editHrefRe = RegExp(
      '(?:^|/)issues/$issueId/edit(?:[?#].*)?\$',
      caseSensitive: false,
    );
    final deleteHrefRe = RegExp(
      '(?:^|/)issues/$issueId(?:[?#].*)?\$',
      caseSensitive: false,
    );

    var hasEditLink = false;
    var hasDeleteLink = false;

    final anchorRe = RegExp(r'<a\b([^>]*)>', caseSensitive: false);
    for (final m in anchorRe.allMatches(html)) {
      final attrs = m.group(1) ?? '';
      final href = decodeHtmlEntities((_extractAttr(attrs, 'href') ?? '').trim());
      if (href.isEmpty) continue;
      final cssClass = (_extractAttr(attrs, 'class') ?? '').toLowerCase();
      final dataMethod = (_extractAttr(attrs, 'data-method') ?? '').toLowerCase().trim();

      if (editHrefRe.hasMatch(href)) {
        hasEditLink = true;
      }

      if (deleteHrefRe.hasMatch(href) &&
          (dataMethod == 'delete' ||
              RegExp(r'\bicon-del\b').hasMatch(cssClass))) {
        hasDeleteLink = true;
      }
    }

    // Also support Rails button_to forms with _method=delete targeting /issues/{id}
    if (!hasDeleteLink) {
      final formRe = RegExp(
        r'<form\b([^>]*)>([\s\S]*?)</form>',
        caseSensitive: false,
      );
      for (final m in formRe.allMatches(html)) {
        final attrs = m.group(1) ?? '';
        final body = m.group(2) ?? '';
        final action = decodeHtmlEntities((_extractAttr(attrs, 'action') ?? '').trim());
        if (deleteHrefRe.hasMatch(action) &&
            RegExp(
              r'<input\b[^>]*name\s*=\s*["\x27]_method["\x27][^>]*value\s*=\s*["\x27]delete["\x27]|<input\b[^>]*value\s*=\s*["\x27]delete["\x27][^>]*name\s*=\s*["\x27]_method["\x27]',
              caseSensitive: false,
            ).hasMatch(body)) {
          hasDeleteLink = true;
          break;
        }
      }
    }

    final hasIssueForm = RegExp(
      r'<form\b[^>]*id\s*=\s*["\x27]issue-form["\x27]',
      caseSensitive: false,
    ).hasMatch(html);

    final hasEditableAttributes = RegExp(
      r'id\s*=\s*["\x27](?:all_attributes|issue_subject|issue_status_id|issue_priority_id|issue_tracker_id)["\x27]|name\s*=\s*["\x27]issue\[(?:subject|status_id|priority_id|tracker_id)\]["\x27]',
      caseSensitive: false,
    ).hasMatch(html);

    final hasNotesInput = RegExp(
      r'id\s*=\s*["\x27]issue_notes["\x27]|name\s*=\s*["\x27]issue\[notes\]["\x27]',
      caseSensitive: false,
    ).hasMatch(html);

    final canEdit = hasEditableAttributes || (hasEditLink && !hasIssueForm);
    final canAddNotes = hasNotesInput || canEdit;

    // Parse workflow-allowed target statuses from <select id="issue_status_id">
    final allowedStatuses = <RedmineIdName>[];
    final statusSelectRe = RegExp(
      r'<select\b([^>]*(?:id\s*=\s*["\x27]issue_status_id["\x27]|name\s*=\s*["\x27]issue\[status_id\]["\x27])[^>]*)>([\s\S]*?)</select>',
      caseSensitive: false,
    );
    final statusMatch = statusSelectRe.firstMatch(html);
    if (statusMatch != null) {
      final optionRe = RegExp(
        r'<option\b([^>]*)>([\s\S]*?)</option>',
        caseSensitive: false,
      );
      final seenIds = <int>{};
      for (final opt in optionRe.allMatches(statusMatch.group(2) ?? '')) {
        final rawVal = (_extractAttr(opt.group(1) ?? '', 'value') ?? '').trim();
        final id = int.tryParse(rawVal);
        if (id == null || id <= 0 || !seenIds.add(id)) continue;
        final label = decodeHtmlEntities(_stripTags(opt.group(2) ?? '')).trim();
        allowedStatuses.add(RedmineIdName(id: id, name: label));
      }
    }

    final editFormSchema =
        (canEdit && hasIssueForm) ? parseNewIssueForm(html) : null;

    return IssuePermissions(
      canEdit: canEdit,
      canDelete: hasDeleteLink,
      canAddNotes: canAddNotes,
      isAuthoritative: true,
      allowedStatuses: allowedStatuses,
      editFormSchema: editFormSchema,
      inlineScripts: extractInlineScripts(html),
    );
  }

  static int? _extractCustomFieldId(String attrs) {
    final idAttr = _extractAttr(attrs, 'id');
    if (idAttr != null) {
      final m = RegExp(
        r'^issue_custom_field_values_(\d+)(?:_|$)',
        caseSensitive: false,
      ).firstMatch(idAttr.trim());
      if (m != null) {
        final id = int.tryParse(m.group(1) ?? '');
        if (id != null && id > 0) return id;
      }
    }
    final nameAttr = _extractAttr(attrs, 'name');
    if (nameAttr != null) {
      final m = RegExp(
        r'issue\[custom_field_values\]\[(\d+)\]',
        caseSensitive: false,
      ).firstMatch(nameAttr);
      if (m != null) {
        final id = int.tryParse(m.group(1) ?? '');
        if (id != null && id > 0) return id;
      }
    }
    final dataId = _extractAttr(attrs, 'data-custom-field-id');
    if (dataId != null) {
      final id = int.tryParse(dataId.trim());
      if (id != null && id > 0) return id;
    }
    return null;
  }

  static String? _extractAttr(String attrs, String name) {
    final re = RegExp(
      r'''\b''' +
          RegExp.escape(name) +
          r'''\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+))''',
      caseSensitive: false,
    );
    final m = re.firstMatch(attrs);
    if (m == null) return null;
    return m.group(1) ?? m.group(2) ?? m.group(3);
  }

  static bool _hasBooleanAttr(String attrs, String name) {
    final re = RegExp(
      r'''\b''' + RegExp.escape(name) + r'''(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+))?(?=\s|$|/)''',
      caseSensitive: false,
    );
    return re.hasMatch(attrs);
  }

  static bool _hasRequiredMarker(String labelInnerHtml) {
    return RegExp(
      r'class\s*=\s*["\x27][^"\x27]*\brequired\b[^"\x27]*["\x27]',
      caseSensitive: false,
    ).hasMatch(labelInnerHtml);
  }

  static String _cleanLabelText(String labelInnerHtml) {
    final withoutReq = labelInnerHtml.replaceAll(
      RegExp(
        r'<span\b[^>]*class\s*=\s*["\x27][^"\x27]*\brequired\b[^"\x27]*["\x27][^>]*>[\s\S]*?</span>',
        caseSensitive: false,
      ),
      '',
    );
    final text = decodeHtmlEntities(_stripTags(withoutReq))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return text.replaceFirst(RegExp(r'[\s\*:：]+$'), '').trim();
  }

  static String _stripTags(String html) => html.replaceAll(RegExp(r'<[^>]+>'), '');

  static String decodeHtmlEntities(String input) {
    if (!input.contains('&')) return input;
    var out = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&apos;', "'");

    out = out.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '');
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    out = out.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '', radix: 16);
      return code != null ? String.fromCharCode(code) : m.group(0)!;
    });
    return out;
  }
}

class _LabelMeta {
  final String name;
  final bool isRequired;
  final int position;

  const _LabelMeta({
    required this.name,
    required this.isRequired,
    required this.position,
  });
}

class _MutableFieldSpec {
  final int id;
  String name;
  String? fieldFormat;
  bool multiple = false;
  bool isRequired;
  int position;
  final List<RedmineCustomFieldPossibleValue> possibleValues = [];

  _MutableFieldSpec({
    required this.id,
    required this.name,
    required this.isRequired,
    required this.position,
    this.fieldFormat,
  });
}
