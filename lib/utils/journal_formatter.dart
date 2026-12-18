import 'package:intl/intl.dart';
import '../data/models/redmine_models.dart';
import '../l10n/app_localizations.dart';

class FormattedJournalDetail {
  final String fieldLabel;
  final String actionVerb;
  final String? oldDisplay;
  final String? newDisplay;
  final String description;
  final int? attachmentId;
  final bool isFileAdded;

  const FormattedJournalDetail({
    required this.fieldLabel,
    this.actionVerb = '',
    this.oldDisplay,
    this.newDisplay,
    required this.description,
    this.attachmentId,
    this.isFileAdded = false,
  });
}

String formatLocalJournalTime(String rawIso) {
  final trimmed = rawIso.trim();
  if (trimmed.isEmpty) return '';
  final parsed = DateTime.tryParse(trimmed);
  if (parsed != null) {
    return DateFormat('yyyy-MM-dd HH:mm').format(parsed.toLocal());
  }
  return trimmed.length >= 16
      ? trimmed.substring(0, 16).replaceAll('T', ' ')
      : trimmed;
}

String formatLocalDateOnly(String rawDateOrIso) {
  final trimmed = rawDateOrIso.trim();
  if (trimmed.isEmpty) return '-';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed)) {
    return trimmed;
  }
  final parsed = DateTime.tryParse(trimmed);
  if (parsed != null) {
    return DateFormat('yyyy-MM-dd').format(parsed.toLocal());
  }
  return trimmed.length >= 10 ? trimmed.substring(0, 10) : trimmed;
}

String formatLocalDateTimeOrDate(String rawDateOrIso) {
  final trimmed = rawDateOrIso.trim();
  if (trimmed.isEmpty) return '-';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed)) {
    return trimmed;
  }
  final parsed = DateTime.tryParse(trimmed);
  if (parsed != null) {
    return DateFormat('yyyy-MM-dd HH:mm').format(parsed.toLocal());
  }
  return trimmed.length >= 16
      ? trimmed.substring(0, 16).replaceAll('T', ' ')
      : trimmed;
}

FormattedJournalDetail formatJournalDetail(
  RedmineJournalDetail detail, {
  required RedmineMetadata metadata,
  Map<int, String> userNamesById = const {},
  AppStrings strings = const AppStrings(ResolvedLanguage.zhHans),
}) {
  final rawOld = (detail.oldValue ?? '').trim();
  final rawNew = (detail.newValue ?? '').trim();

  if (detail.property == 'attachment') {
    final attId = int.tryParse(detail.name.trim());
    if (rawNew.isNotEmpty) {
      return FormattedJournalDetail(
        fieldLabel: strings.journalFileLabel,
        actionVerb: strings.journalAddedVerb,
        newDisplay: rawNew,
        description: '$rawNew ${strings.journalAddedVerb}',
        attachmentId: attId,
        isFileAdded: true,
      );
    }
    final removed = rawOld.isNotEmpty ? rawOld : detail.name;
    return FormattedJournalDetail(
      fieldLabel: strings.journalFileLabel,
      actionVerb: strings.journalDeletedVerb,
      oldDisplay: removed,
      description: '$removed ${strings.journalDeletedVerb}',
    );
  }

  if (detail.property == 'cf') {
    final cfId = int.tryParse(detail.name.trim());
    final cf = cfId == null
        ? null
        : metadata.customFields.cast<RedmineCustomFieldDef?>().firstWhere(
              (c) => c?.id == cfId,
              orElse: () => null,
            );
    final label = (cf != null && cf.name.isNotEmpty)
        ? cf.name
        : strings.journalCustomFieldFallback(detail.name);

    if (cf != null && cf.isAttachment) {
      final newAttId = int.tryParse(rawNew);
      if (newAttId != null) {
        return FormattedJournalDetail(
          fieldLabel: label,
          actionVerb: strings.journalUpdatedVerb,
          description: strings.journalUpdatedVerb,
          attachmentId: newAttId,
        );
      }
      if (rawOld.isNotEmpty && rawNew.isEmpty) {
        return FormattedJournalDetail(
          fieldLabel: label,
          actionVerb: strings.journalDeletedVerb,
          description: strings.journalDeletedVerb,
        );
      }
      return FormattedJournalDetail(
        fieldLabel: label,
        actionVerb: strings.journalUpdatedVerb,
        description: strings.journalUpdatedVerb,
      );
    }

    return _formatValueTransition(
      fieldLabel: label,
      oldDisplay: rawOld,
      newDisplay: rawNew,
      strings: strings,
    );
  }

  // property == 'attr' or other
  final attr = detail.name.trim();
  switch (attr) {
    case 'status_id':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrStatus,
        oldDisplay: _lookupById(
          rawOld,
          metadata.statuses.map((s) => MapEntry(s.id, s.name)),
        ),
        newDisplay: _lookupById(
          rawNew,
          metadata.statuses.map((s) => MapEntry(s.id, s.name)),
        ),
        strings: strings,
      );
    case 'priority_id':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrPriority,
        oldDisplay: _lookupById(
          rawOld,
          metadata.priorities.map((p) => MapEntry(p.id, p.name)),
        ),
        newDisplay: _lookupById(
          rawNew,
          metadata.priorities.map((p) => MapEntry(p.id, p.name)),
        ),
        strings: strings,
      );
    case 'tracker_id':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrTracker,
        oldDisplay: _lookupById(
          rawOld,
          metadata.trackers.map((t) => MapEntry(t.id, t.name)),
        ),
        newDisplay: _lookupById(
          rawNew,
          metadata.trackers.map((t) => MapEntry(t.id, t.name)),
        ),
        strings: strings,
      );
    case 'project_id':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrProject,
        oldDisplay: _lookupById(
          rawOld,
          metadata.projects.map((p) => MapEntry(p.id, p.name)),
        ),
        newDisplay: _lookupById(
          rawNew,
          metadata.projects.map((p) => MapEntry(p.id, p.name)),
        ),
        strings: strings,
      );
    case 'assigned_to_id':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrAssignee,
        oldDisplay: _lookupUser(rawOld, userNamesById),
        newDisplay: _lookupUser(rawNew, userNamesById),
        strings: strings,
      );
    case 'due_date':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrDueDate,
        oldDisplay: rawOld,
        newDisplay: rawNew,
        strings: strings,
      );
    case 'start_date':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrStartDate,
        oldDisplay: rawOld,
        newDisplay: rawNew,
        strings: strings,
      );
    case 'done_ratio':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrDoneRatio,
        oldDisplay: rawOld.isEmpty ? '' : '$rawOld%',
        newDisplay: rawNew.isEmpty ? '' : '$rawNew%',
        strings: strings,
      );
    case 'subject':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrSubject,
        oldDisplay: rawOld,
        newDisplay: rawNew,
        strings: strings,
      );
    case 'description':
      if (rawOld.isNotEmpty &&
          rawNew.isNotEmpty &&
          (rawOld.length > 60 || rawNew.length > 60)) {
        return FormattedJournalDetail(
          fieldLabel: strings.journalAttrDescription,
          actionVerb: strings.journalUpdatedVerb,
          description: strings.journalUpdatedVerb,
        );
      }
      return _formatValueTransition(
        fieldLabel: strings.journalAttrDescription,
        oldDisplay: stripHtmlToText(rawOld),
        newDisplay: stripHtmlToText(rawNew),
        strings: strings,
      );
    case 'category_id':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrCategory,
        oldDisplay: rawOld,
        newDisplay: rawNew,
        strings: strings,
      );
    case 'fixed_version_id':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrVersion,
        oldDisplay: rawOld,
        newDisplay: rawNew,
        strings: strings,
      );
    case 'estimated_hours':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrEstimatedHours,
        oldDisplay: rawOld.isEmpty ? '' : strings.hoursUnit(rawOld),
        newDisplay: rawNew.isEmpty ? '' : strings.hoursUnit(rawNew),
        strings: strings,
      );
    case 'parent_id':
      return _formatValueTransition(
        fieldLabel: strings.journalAttrParent,
        oldDisplay: rawOld.isEmpty ? '' : '#$rawOld',
        newDisplay: rawNew.isEmpty ? '' : '#$rawNew',
        strings: strings,
      );
    case 'is_private':
      String formatBool(String v) => (v == '1' || v.toLowerCase() == 'true')
          ? strings.boolYes
          : (v.isEmpty ? '' : strings.boolNo);
      return _formatValueTransition(
        fieldLabel: strings.journalAttrPrivate,
        oldDisplay: formatBool(rawOld),
        newDisplay: formatBool(rawNew),
        strings: strings,
      );
    default:
      return _formatValueTransition(
        fieldLabel: attr.isEmpty ? strings.journalAttrFallback : attr,
        oldDisplay: rawOld,
        newDisplay: rawNew,
        strings: strings,
      );
  }
}

String _lookupById(String rawId, Iterable<MapEntry<int, String>> entries) {
  if (rawId.isEmpty) return '';
  final id = int.tryParse(rawId);
  if (id == null) return rawId;
  for (final e in entries) {
    if (e.key == id && e.value.isNotEmpty) return e.value;
  }
  return '#$id';
}

String _lookupUser(String rawId, Map<int, String> userNamesById) {
  if (rawId.isEmpty) return '';
  final id = int.tryParse(rawId);
  if (id == null) return rawId;
  final name = userNamesById[id];
  if (name != null && name.isNotEmpty) return name;
  return '#$id';
}

FormattedJournalDetail _formatValueTransition({
  required String fieldLabel,
  required String oldDisplay,
  required String newDisplay,
  required AppStrings strings,
}) {
  if (oldDisplay.isEmpty && newDisplay.isNotEmpty) {
    return FormattedJournalDetail(
      fieldLabel: fieldLabel,
      actionVerb: strings.journalSetToVerb,
      newDisplay: newDisplay,
      description: '${strings.journalSetToVerb} $newDisplay',
    );
  }
  if (oldDisplay.isNotEmpty && newDisplay.isNotEmpty) {
    return FormattedJournalDetail(
      fieldLabel: fieldLabel,
      actionVerb: strings.journalChangedVerb,
      oldDisplay: oldDisplay,
      newDisplay: newDisplay,
      description:
          '${strings.journalChangedFromMid.trimLeft()}$oldDisplay${strings.journalChangedToMid}$newDisplay',
    );
  }
  if (oldDisplay.isNotEmpty && newDisplay.isEmpty) {
    return FormattedJournalDetail(
      fieldLabel: fieldLabel,
      actionVerb: strings.journalDeletedVerb,
      oldDisplay: oldDisplay,
      description: strings.journalDeletedWithOld(oldDisplay),
    );
  }
  return FormattedJournalDetail(
    fieldLabel: fieldLabel,
    actionVerb: strings.journalUpdatedVerb,
    description: strings.journalUpdatedVerb,
  );
}
