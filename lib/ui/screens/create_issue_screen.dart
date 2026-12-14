import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../../data/api/redmine_api_client.dart';
import '../../data/models/redmine_models.dart';
import '../../data/models/site_script_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../services/local_file_store.dart';
import '../../services/photo_processor.dart';
import '../../services/site_script/site_script_engine.dart';
import '../../services/site_script/virtual_form.dart';
import '../../utils/redmine_validation_helper.dart';
import '../widgets/authenticated_image.dart';
import '../widgets/local_photo_image.dart';
import '../widgets/searchable_picker_sheet.dart';
import '../widgets/site_rule_indicator.dart';
import '../widgets/site_script_debug_sheet.dart';
import '../widgets/voice_text_field.dart';
import 'photo_annotate_screen.dart';

class CreateIssueScreen extends ConsumerStatefulWidget {
  final RedmineMetadata? metadata;
  final int? initialProjectId;
  final OutboxDraft? editingDraft;

  const CreateIssueScreen({
    super.key,
    this.metadata,
    this.initialProjectId,
    this.editingDraft,
  });

  @override
  ConsumerState<CreateIssueScreen> createState() => _CreateIssueScreenState();
}

class _CreateIssueScreenState extends ConsumerState<CreateIssueScreen> {
  final _formKey = GlobalKey<FormState>();
  final _dueDateFieldKey = GlobalKey<FormFieldState<DateTime?>>();
  final _subjectCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _picker = ImagePicker();
  final Map<int, TextEditingController> _textCfCtrls = {};
  final Map<int, String> _cfValues = {};
  final Map<int, List<RedmineIdName>> _assigneesByProject = {};
  final List<String> _photoPaths = [];

  int? _projectId;
  int? _trackerId;
  int? _priorityId;
  int? _targetPhotoCfId;
  int? _assignedToId;
  String _assignedToName = '';
  DateTime? _dueDate;
  bool _loadingAssignees = false;
  bool _loadingFormSchema = false;
  bool _applyWatermark = false;
  bool _submitting = false;
  String _submitProgress = '';
  String? _photoValidationError;
  LearnedRequiredFields _learnedRequired = const LearnedRequiredFields();
  ProjectFormSchema? _formSchema;
  List<SiteScript> _siteScripts = const [];
  SiteScriptEngine? _scriptEngine;
  bool _priorityManuallyEdited = false;
  int _schemaLoadEpoch = 0;
  int _formRevision = 0;

  bool get _isEditingDraft => widget.editingDraft != null;

  @override
  void initState() {
    super.initState();
    _applyWatermark = ref.read(appSettingsProvider).watermarkEnabled;
    final draft = widget.editingDraft;
    if (draft != null) {
      _initFromDraft(draft);
      return;
    }
    final meta = widget.metadata;
    if (meta != null && meta.projects.isNotEmpty) {
      _projectId = widget.initialProjectId ?? meta.projects.first.id;
      _initDefaultsForProject(_projectId!);
    }
  }

  void _initFromDraft(OutboxDraft draft) {
    final meta = widget.metadata;
    final payload = draft.payload;

    final payloadProjectId = (payload['project_id'] as num?)?.toInt();
    final candidateProjectId = payloadProjectId ??
        (draft.projectId > 0 ? draft.projectId : null) ??
        widget.initialProjectId;
    if (meta != null && meta.projects.isNotEmpty) {
      _projectId = (candidateProjectId != null &&
              meta.projects.any((p) => p.id == candidateProjectId))
          ? candidateProjectId
          : meta.projects.first.id;
    } else {
      _projectId = candidateProjectId;
    }

    final trackers = meta?.trackersForProject(_projectId) ?? const [];
    final payloadTrackerId = (payload['tracker_id'] as num?)?.toInt();
    _trackerId = (payloadTrackerId != null &&
            (trackers.isEmpty || trackers.any((t) => t.id == payloadTrackerId)))
        ? payloadTrackerId
        : (trackers.isNotEmpty ? trackers.first.id : null);

    final priorities = meta?.priorities ?? const [];
    final payloadPriorityId = (payload['priority_id'] as num?)?.toInt();
    _priorityId = (payloadPriorityId != null &&
            (priorities.isEmpty ||
                priorities.any((p) => p.id == payloadPriorityId)))
        ? payloadPriorityId
        : (priorities.isNotEmpty ? priorities.first.id : null);

    _subjectCtrl.text = (payload['subject'] as String?) ?? '';
    _descCtrl.text = (payload['description'] as String?) ?? '';
    _assignedToId = (payload['assigned_to_id'] as num?)?.toInt();
    if (_assignedToId != null) {
      _assignedToName = '#$_assignedToId';
    }
    final dueRaw = (payload['due_date'] as String?) ?? '';
    if (dueRaw.isNotEmpty) {
      _dueDate = DateTime.tryParse(dueRaw);
    }

    _cfValues.clear();
    final rawCfs = payload['custom_fields'];
    if (rawCfs is List) {
      for (final item in rawCfs.whereType<Map>()) {
        final id = (item['id'] as num?)?.toInt();
        final val = item['value']?.toString() ?? '';
        if (id != null && val.isNotEmpty) {
          _cfValues[id] = val;
        }
      }
    }

    _photoPaths
      ..clear()
      ..addAll(draft.photoPaths);
    _targetPhotoCfId = draft.targetPhotoCfId;
    _priorityManuallyEdited = true;

    if (_projectId != null) {
      _loadLearnedRequiredForCurrentTracker();
      _loadFormSchemaForCurrentScope();
      _loadAssigneesForProject(_projectId!);
    }
  }

  Future<void> _initDefaultsForProject(int projectId) async {
    final meta = widget.metadata;
    final server = ref.read(activeServerProvider);
    if (meta == null) return;

    final trackers = meta.trackersForProject(projectId);
    final db = ref.read(appDatabaseProvider);
    final saved = server == null
        ? const <String, dynamic>{}
        : await db.loadFieldDefaults(server.id, projectId);

    final savedTracker = saved['tracker_id'] as int?;
    final resolvedTrackerId =
        (savedTracker != null && trackers.any((t) => t.id == savedTracker))
            ? savedTracker
            : (trackers.isNotEmpty ? trackers.first.id : null);

    final learned = server == null
        ? const LearnedRequiredFields()
        : await db.loadLearnedRequiredFields(
            server.id,
            projectId,
            resolvedTrackerId,
          );

    if (!mounted) return;
    setState(() {
      _trackerId = resolvedTrackerId;
      _learnedRequired = learned;
      _formSchema = null;
      _siteScripts = const [];
      _scriptEngine = null;
      _priorityManuallyEdited = false;
      _photoValidationError = null;
      _formRevision++;

      final savedPriority = saved['priority_id'] as int?;
      final defaultPriority = meta.priorities
          .cast<RedminePriority?>()
          .firstWhere((p) => p?.isDefault == true, orElse: () => null);
      _priorityId = (savedPriority != null &&
              meta.priorities.any((p) => p.id == savedPriority))
          ? savedPriority
          : (defaultPriority?.id ??
              (meta.priorities.isNotEmpty ? meta.priorities.first.id : null));

      _cfValues.clear();
      for (final ctrl in _textCfCtrls.values) {
        ctrl.text = '';
      }
      final savedCfs = saved['custom_fields'];
      if (savedCfs is Map) {
        savedCfs.forEach((k, v) {
          final id = int.tryParse(k.toString());
          if (id != null && v != null && v.toString().isNotEmpty) {
            _cfValues[id] = v.toString();
            _textCfCtrls[id]?.text = v.toString();
          }
        });
      }

      final cfs = meta.customFieldsForProjectAndTracker(
        projectId: projectId,
        trackerId: _trackerId,
      );
      _targetPhotoCfId = findAsFoundPictureField(cfs)?.id;
      _assignedToId = null;
      _assignedToName = '';
      _dueDate = null;
    });
    _loadFormSchemaForCurrentScope();
    _loadAssigneesForProject(projectId);
  }

  Future<void> _loadFormSchemaForCurrentScope() async {
    final pid = _projectId;
    final tid = _trackerId;
    if (pid == null) return;

    final epoch = ++_schemaLoadEpoch;
    final server = ref.read(activeServerProvider);
    final db = ref.read(appDatabaseProvider);
    final meta = widget.metadata;
    final needsNonAdminHint = !(meta?.hasAuthoritativeCustomFields ?? true);

    if (server != null) {
      final cached = await db.loadProjectFormSchema(server.id, pid, tid);
      final cachedScripts = await db.loadSiteScripts(server.id, pid);
      if (!mounted || epoch != _schemaLoadEpoch) return;
      final initialScripts = cachedScripts.isNotEmpty
          ? cachedScripts
          : ((cached != null && cached.inlineScripts.isNotEmpty)
              ? SiteScriptEngine.analyzeScripts(
                  serverId: server.id,
                  projectId: pid,
                  rawSources: cached.inlineScripts,
                )
              : const <SiteScript>[]);
      if ((cached != null && !cached.isEmpty) || initialScripts.isNotEmpty) {
        setState(() {
          if (cached != null && !cached.isEmpty) {
            _formSchema = cached;
            final scoped = _scopedCustomFields();
            final attIds =
                scoped.where((c) => c.isAttachment).map((c) => c.id).toSet();
            if (_targetPhotoCfId == null ||
                (attIds.isNotEmpty && !attIds.contains(_targetPhotoCfId))) {
              _targetPhotoCfId = findAsFoundPictureField(scoped)?.id;
            }
          }
          if (initialScripts.isNotEmpty) {
            _siteScripts = initialScripts;
          }
          _rebuildScriptEngineInState(applyDefaults: true);
        });
      }
    }

    final client = ref.read(apiClientProvider);
    if (client == null) return;

    if (needsNonAdminHint && mounted && epoch == _schemaLoadEpoch) {
      setState(() => _loadingFormSchema = true);
    }

    try {
      final fresh = await client.fetchProjectFormSchema(
        projectId: pid,
        trackerId: tid,
      );
      if (!mounted || epoch != _schemaLoadEpoch) return;
      if (!fresh.isEmpty) {
        // Never downgrade a cached authoritative HTML schema with a non-authoritative fallback
        final keepExisting = (_formSchema?.isAuthoritative ?? false) &&
            !fresh.isAuthoritative;
        if (!keepExisting) {
          List<SiteScript>? analyzedScripts;
          if (fresh.isAuthoritative && server != null) {
            analyzedScripts = SiteScriptEngine.analyzeScripts(
              serverId: server.id,
              projectId: pid,
              rawSources: fresh.inlineScripts,
            );
            await db.replaceSiteScripts(server.id, pid, analyzedScripts);
            ref.invalidate(siteScriptsProvider((serverId: server.id, projectId: pid)));
          }
          if (server != null) {
            await db.saveProjectFormSchema(server.id, pid, tid, fresh);
          }
          if (!mounted || epoch != _schemaLoadEpoch) return;
          setState(() {
            _formSchema = fresh;
            final scoped = _scopedCustomFields();
            final attIds =
                scoped.where((c) => c.isAttachment).map((c) => c.id).toSet();
            if (_targetPhotoCfId == null ||
                (attIds.isNotEmpty && !attIds.contains(_targetPhotoCfId))) {
              _targetPhotoCfId = findAsFoundPictureField(scoped)?.id;
            }
            if (analyzedScripts != null) {
              _siteScripts = analyzedScripts;
            }
            _rebuildScriptEngineInState(applyDefaults: true);
          });
        }
      }
    } catch (_) {
      // Offline / error: keep cached schema gracefully
    } finally {
      if (mounted && epoch == _schemaLoadEpoch) {
        setState(() => _loadingFormSchema = false);
      }
    }
  }

  Future<void> _loadLearnedRequiredForCurrentTracker() async {
    final server = ref.read(activeServerProvider);
    final pid = _projectId;
    if (server == null || pid == null) return;
    final learned = await ref
        .read(appDatabaseProvider)
        .loadLearnedRequiredFields(server.id, pid, _trackerId);
    if (!mounted) return;
    setState(() {
      _learnedRequired = learned;
      _photoValidationError = null;
    });
  }

  Future<void> _loadAssigneesForProject(int projectId) async {
    if (_assigneesByProject.containsKey(projectId)) return;
    final client = ref.read(apiClientProvider);
    if (client == null) return;
    if (mounted) setState(() => _loadingAssignees = true);
    try {
      final list = await client.fetchProjectAssignees(projectId);
      if (mounted) {
        setState(() {
          _assigneesByProject[projectId] = list;
          if (_assignedToId != null && _projectId == projectId) {
            final match = list.cast<RedmineIdName?>().firstWhere(
                  (m) => m?.id == _assignedToId,
                  orElse: () => null,
                );
            if (match != null) {
              _assignedToName = match.name;
            }
          }
        });
      }
    } catch (_) {
      // Offline / permission restricted: leave assignees empty gracefully
    } finally {
      if (mounted) setState(() => _loadingAssignees = false);
    }
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _descCtrl.dispose();
    for (final c in _textCfCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  bool _isCfRequired(RedmineCustomFieldDef cf) =>
      cf.isRequired || _learnedRequired.customFieldIds.contains(cf.id);

  bool _isCoreRequired(String coreKey) =>
      _learnedRequired.coreFields.contains(coreKey) ||
      (_formSchema?.requiredCoreFields.contains(coreKey) ?? false);

  RedmineProject? _currentProject() {
    final meta = widget.metadata;
    if (meta == null || _projectId == null) return null;
    return meta.projects.cast<RedmineProject?>().firstWhere(
          (p) => p?.id == _projectId,
          orElse: () => null,
        );
  }

  String _findFirstMatchingCfValue(RegExp pattern) {
    final meta = widget.metadata;
    if (meta == null) return '';
    for (final cf in meta.customFields) {
      if (pattern.hasMatch(cf.name)) {
        final v = _cfValues[cf.id];
        if (v != null && v.trim().isNotEmpty) return v.trim();
      }
    }
    return '';
  }

  Future<void> _capturePhoto(ImageSource source) async {
    final s = AppStrings.of(context);
    try {
      if (source == ImageSource.gallery) {
        final pickedList = await _picker.pickMultiImage();
        for (final xfile in pickedList) {
          await _processAndAddPhoto(xfile.path);
        }
      } else {
        final picked = await _picker.pickImage(source: ImageSource.camera);
        if (picked != null) {
          await _processAndAddPhoto(picked.path);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.photoPickError('$e'))),
        );
      }
    }
  }

  Future<void> _processAndAddPhoto(String rawPath) async {
    final settings = ref.read(appSettingsProvider);
    final compressed = await PhotoProcessor.compressPhotoFile(
      rawPath,
      maxDimension: settings.photoMaxDimension,
      quality: settings.photoJpegQuality,
    );

    var finalPath = compressed;
    if (_applyWatermark) {
      finalPath = await PhotoProcessor.renderAnnotatedAndWatermarkedPhoto(
        srcPath: compressed,
        strokes: const [],
        watermark: WatermarkData(
          projectName: _currentProject()?.name ?? '',
          unitName: _findFirstMatchingCfValue(
            RegExp(r'unit|area|单元|区域', caseSensitive: false),
          ),
          discipline: _findFirstMatchingCfValue(
            RegExp(r'discipline|专业', caseSensitive: false),
          ),
        ),
        settings: settings.copyWith(watermarkEnabled: true),
      );
    }

    if (mounted) {
      setState(() {
        _photoPaths.add(finalPath);
        _photoValidationError = null;
      });
    }
  }

  Future<void> _annotatePhoto(int index) async {
    final updated = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PhotoAnnotateScreen(
          imagePath: _photoPaths[index],
          projectName: _currentProject()?.name ?? '',
          unitName: _findFirstMatchingCfValue(
            RegExp(r'unit|area|单元|区域', caseSensitive: false),
          ),
          discipline: _findFirstMatchingCfValue(
            RegExp(r'discipline|专业', caseSensitive: false),
          ),
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _photoPaths[index] = updated);
    }
  }

  List<RedmineCustomFieldDef> _scopedCustomFields() {
    final base = widget.metadata?.customFieldsForProjectAndTracker(
          projectId: _projectId,
          trackerId: _trackerId,
        ) ??
        const <RedmineCustomFieldDef>[];
    return mergeCustomFieldsWithSchema(base, _formSchema);
  }

  String _cfCurrentValue(RedmineCustomFieldDef cf) =>
      (_textCfCtrls[cf.id]?.text ?? _cfValues[cf.id] ?? '').trim();

  List<String> _validateBeforeAction(AppStrings s) {
    final meta = widget.metadata;
    final trackers =
        meta?.trackersForProject(_projectId) ?? const <RedmineTracker>[];
    final scopedCfs = _scopedCustomFields();
    final missing = <String>[];

    // Check required photo CF
    String? photoError;
    if (_photoPaths.isEmpty) {
      final requiredAttCfs =
          scopedCfs.where((cf) => cf.isAttachment && _isCfRequired(cf)).toList();
      if (requiredAttCfs.isNotEmpty) {
        final targetCf = _targetPhotoCfId == null
            ? requiredAttCfs.first
            : requiredAttCfs.cast<RedmineCustomFieldDef?>().firstWhere(
                  (c) => c?.id == _targetPhotoCfId,
                  orElse: () => requiredAttCfs.first,
                )!;
        photoError = s.pleaseAddPhotoForField(targetCf.name);
        missing.add(targetCf.name);
      }
    }

    if (_subjectCtrl.text.trim().isEmpty) {
      missing.add(s.subjectFieldLabel.replaceAll(' *', ''));
    }
    if (_isCoreRequired('description') && _descCtrl.text.trim().isEmpty) {
      missing.add(s.descFieldLabel(required: false));
    }
    if (meta != null) {
      if (_projectId == null) {
        missing.add(s.projectFieldLabel.replaceAll(' *', ''));
      }
      if (trackers.isNotEmpty && _trackerId == null) {
        missing.add(s.trackerFieldLabel.replaceAll(' *', ''));
      }
      if (meta.priorities.isNotEmpty && _priorityId == null) {
        missing.add(s.priorityFieldLabel.replaceAll(' *', ''));
      }
    }
    for (final cf in scopedCfs) {
      if (cf.isAttachment) continue;
      if (_isCfRequired(cf) && _cfCurrentValue(cf).isEmpty) {
        missing.add(cf.name);
      }
    }
    if (_isCoreRequired('assigned_to_id') && _assignedToId == null) {
      missing.add(s.assigneeLabel(required: false));
    }
    if (_isCoreRequired('due_date') && _dueDate == null) {
      missing.add(s.dueDateLabel(required: false));
    }

    _formKey.currentState?.validate();
    setState(() => _photoValidationError = photoError);
    return missing;
  }

  Map<String, dynamic> _buildPayload() {
    final cfEntries = <Map<String, dynamic>>[];
    final scopedCfs = _scopedCustomFields();

    for (final cf in scopedCfs) {
      if (cf.isAttachment) continue;
      final val = _cfCurrentValue(cf);
      if (val.isNotEmpty) {
        cfEntries.add({'id': cf.id, 'value': val});
      }
    }

    return {
      if (_projectId != null) 'project_id': _projectId,
      if (_trackerId != null) 'tracker_id': _trackerId,
      if (_priorityId != null) 'priority_id': _priorityId,
      if (_assignedToId != null) 'assigned_to_id': _assignedToId,
      if (_dueDate != null)
        'due_date': DateFormat('yyyy-MM-dd').format(_dueDate!),
      'subject': _subjectCtrl.text.trim(),
      if (_descCtrl.text.trim().isNotEmpty)
        'description': _descCtrl.text.trim(),
      if (cfEntries.isNotEmpty) 'custom_fields': cfEntries,
    };
  }

  Future<void> _rememberFieldDefaults() async {
    final server = ref.read(activeServerProvider);
    final pid = _projectId;
    if (server == null || pid == null) return;

    final savedCfs = <String, String>{};
    for (final entry in _cfValues.entries) {
      if (entry.value.trim().isNotEmpty) {
        savedCfs['${entry.key}'] = entry.value.trim();
      }
    }
    _textCfCtrls.forEach((id, ctrl) {
      if (ctrl.text.trim().isNotEmpty) {
        savedCfs['$id'] = ctrl.text.trim();
      }
    });

    await ref.read(appDatabaseProvider).saveFieldDefaults(server.id, pid, {
      if (_trackerId != null) 'tracker_id': _trackerId,
      if (_priorityId != null) 'priority_id': _priorityId,
      'custom_fields': savedCfs,
    });
    await ref.read(serversProvider.notifier).setLastProject(server.id, pid);
  }

  Map<String, String> _currentFormValuesMap() {
    final map = <String, String>{
      '#issue_tracker_id': '${_trackerId ?? ''}',
      '#issue_priority_id': '${_priorityId ?? ''}',
      '#issue_assigned_to_id': '${_assignedToId ?? ''}',
      '#issue_subject': _subjectCtrl.text,
      '#issue_description': _descCtrl.text,
      '#issue_due_date':
          _dueDate != null ? DateFormat('yyyy-MM-dd').format(_dueDate!) : '',
    };
    for (final cf in _scopedCustomFields()) {
      if (cf.isAttachment) continue;
      map['#issue_custom_field_values_${cf.id}'] = _cfCurrentValue(cf);
    }
    return map;
  }

  VirtualForm _buildVirtualFormSnapshot() {
    final meta = widget.metadata;
    final fields = <String, VirtualField>{
      '#issue_tracker_id': VirtualField(
        selector: '#issue_tracker_id',
        value: '${_trackerId ?? ''}',
      ),
      '#issue_priority_id': VirtualField(
        selector: '#issue_priority_id',
        value: '${_priorityId ?? ''}',
        options: meta?.priorities
                .map((p) => VirtualOption(value: '${p.id}', label: p.name))
                .toList() ??
            const [],
      ),
      '#issue_status_id': VirtualField(selector: '#issue_status_id'),
      '#issue_assigned_to_id': VirtualField(
        selector: '#issue_assigned_to_id',
        value: '${_assignedToId ?? ''}',
      ),
      '#issue_subject': VirtualField(
        selector: '#issue_subject',
        value: _subjectCtrl.text,
      ),
      '#issue_description': VirtualField(
        selector: '#issue_description',
        value: _descCtrl.text,
      ),
      '#issue_due_date': VirtualField(
        selector: '#issue_due_date',
        value: _dueDate != null
            ? DateFormat('yyyy-MM-dd').format(_dueDate!)
            : '',
      ),
    };

    for (final cf in _scopedCustomFields()) {
      if (cf.isAttachment) continue;
      final sel = '#issue_custom_field_values_${cf.id}';
      final opts = cf.isList
          ? <VirtualOption>[
              VirtualOption(value: '', label: ''),
              for (final pv in cf.possibleValues)
                VirtualOption(value: pv.value, label: pv.label),
            ]
          : <VirtualOption>[];
      fields[sel] = VirtualField(
        selector: sel,
        value: _cfCurrentValue(cf),
        options: opts,
      );
    }

    return VirtualForm(isNewIssue: true, fields: fields);
  }

  void _rebuildScriptEngineInState({required bool applyDefaults}) {
    if (_siteScripts.isEmpty) {
      _scriptEngine = null;
      return;
    }

    final engine = SiteScriptEngine.forForm(
      scripts: _siteScripts,
      form: _buildVirtualFormSnapshot(),
    );
    _scriptEngine = engine;
    final eff = engine.effects;
    final meta = widget.metadata;

    if (meta != null) {
      final visiblePriorities = eff.filterPriorities(meta.priorities);
      if (applyDefaults &&
          !_priorityManuallyEdited &&
          eff.defaultPriorityId != null &&
          visiblePriorities.any((p) => p.id == eff.defaultPriorityId)) {
        _priorityId = eff.defaultPriorityId;
      } else if (_priorityId != null &&
          visiblePriorities.isNotEmpty &&
          !visiblePriorities.any((p) => p.id == _priorityId)) {
        _priorityId = (eff.defaultPriorityId != null &&
                visiblePriorities.any((p) => p.id == eff.defaultPriorityId))
            ? eff.defaultPriorityId
            : null;
      }
    }

    for (final entry in eff.derivedCustomFieldValues.entries) {
      final cur = _cfValues[entry.key] ?? _textCfCtrls[entry.key]?.text ?? '';
      if ((entry.value.isNotEmpty || cur.isNotEmpty) && cur != entry.value) {
        _cfValues[entry.key] = entry.value;
        _textCfCtrls.putIfAbsent(entry.key, () => TextEditingController()).text =
            entry.value;
        _formRevision++;
      }
    }
  }

  Future<void> _handleSaveDraftTap() async {
    final s = AppStrings.of(context);
    final missing = _validateBeforeAction(s);
    final scriptResult = _scriptEngine?.validateSubmit(_currentFormValuesMap());
    final hasScriptBlock = scriptResult != null && scriptResult.blocked;

    if (missing.isEmpty && !hasScriptBlock) {
      await _saveToOutbox();
      return;
    }

    final buffer = StringBuffer();
    if (missing.isNotEmpty) {
      buffer.write(s.draftIncompleteDialogBody(missing));
    }
    if (hasScriptBlock && scriptResult.messages.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.write('\n\n');
      buffer.write(scriptResult.messages.join('\n\n'));
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          missing.isNotEmpty
              ? s.draftIncompleteDialogTitle
              : s.siteScriptDraftWarningTitle,
        ),
        content: Text(buffer.toString()),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.backToCompleteButton),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.saveDraftAnywayButton),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await _saveToOutbox();
    }
  }

  Future<void> _saveToOutbox({String? errorNote}) async {
    final s = AppStrings.of(context);
    final server = ref.read(activeServerProvider);
    final existing = widget.editingDraft;
    final resolvedServerId = existing?.serverId ?? server?.id;
    if (resolvedServerId == null) return;
    if (server != null) {
      await _rememberFieldDefaults();
    }

    final keptTokens = <String, String>{};
    if (existing != null) {
      for (final path in _photoPaths) {
        final token = existing.uploadedTokens[path];
        if (token != null && token.isNotEmpty) {
          keptTokens[path] = token;
        }
      }
    }

    final now = DateTime.now();
    final draft = OutboxDraft(
      id: existing?.id ?? const Uuid().v4(),
      serverId: resolvedServerId,
      type: OutboxDraftType.create,
      projectId: _projectId ?? existing?.projectId ?? 0,
      projectName: _currentProject()?.name ?? existing?.projectName ?? '',
      summary: _subjectCtrl.text.trim().isEmpty
          ? s.untitledDraftSummary(_photoPaths.length)
          : _subjectCtrl.text.trim(),
      payload: _buildPayload(),
      photoPaths: List<String>.from(_photoPaths),
      targetPhotoCfId: _targetPhotoCfId,
      uploadedTokens: keptTokens,
      status: errorNote != null ? OutboxStatus.failed : OutboxStatus.pending,
      errorMessage: errorNote,
      retryCount: 0,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    await ref.read(outboxProvider.notifier).saveDraft(draft);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existing != null ? s.draftUpdatedSnack : s.savedToOutboxSnack,
          ),
        ),
      );
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _submitNow() async {
    final s = AppStrings.of(context);
    final missing = _validateBeforeAction(s);
    if (missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.missingRequiredSummary(missing))),
      );
      return;
    }

    final scriptResult = _scriptEngine?.validateSubmit(_currentFormValuesMap());
    if (scriptResult != null && scriptResult.blocked && mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.siteScriptBlockedTitle),
          content: Text(
            scriptResult.messages.isNotEmpty
                ? scriptResult.messages.join('\n\n')
                : s.validationFailedDialogTitle,
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.backToEdit),
            ),
          ],
        ),
      );
      return;
    }

    final client = ref.read(apiClientProvider);
    if (client == null) return;

    setState(() {
      _submitting = true;
      _submitProgress = s.preparingSubmit;
    });

    try {
      await _rememberFieldDefaults();
      final uploaded = <UploadedFileToken>[];
      for (var i = 0; i < _photoPaths.length; i++) {
        if (mounted) {
          setState(
            () => _submitProgress =
                s.uploadingPhotoProgress(i + 1, _photoPaths.length),
          );
        }
        final filePath = _photoPaths[i];
        uploaded.add(await client.uploadFile(filePath, p.basename(filePath)));
      }

      if (mounted) setState(() => _submitProgress = s.creatingIssueProgress);
      final created = await client.createIssue(
        fields: _buildPayload(),
        uploadedPhotos: uploaded,
        asFoundCfId: _targetPhotoCfId,
      );

      if (widget.editingDraft != null) {
        await ref
            .read(outboxProvider.notifier)
            .deleteDraft(widget.editingDraft!.id);
      }
      if (_photoPaths.isNotEmpty) {
        final stillReferenced = <String>{
          for (final d in ref.read(outboxProvider)) ...d.photoPaths,
        };
        await LocalFileStore.deleteAll(
          _photoPaths.where((path) => !stillReferenced.contains(path)),
        );
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.createdIssueSnack(created.id, created.subject))),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);

      final valErr = tryExtractRedmineValidationError(e);
      if (valErr != null) {
        final scopedCfs = _scopedCustomFields();
        final newlyLearned =
            extractRequiredFieldsFromErrors(valErr.errors, scopedCfs);
        if (!newlyLearned.isEmpty) {
          final merged = _learnedRequired.merge(newlyLearned);
          final server = ref.read(activeServerProvider);
          if (server != null && _projectId != null) {
            await ref.read(appDatabaseProvider).saveLearnedRequiredFields(
                  server.id,
                  _projectId!,
                  _trackerId,
                  merged,
                );
          }
          if (mounted) {
            setState(() => _learnedRequired = merged);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _validateBeforeAction(s);
            });
          }
        }

        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(s.validationFailedDialogTitle),
            content: SingleChildScrollView(
              child: Text(
                s.validationFailedDialogBody(
                  valErr.errors,
                  learned: !newlyLearned.isEmpty,
                ),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(s.backToEdit),
              ),
            ],
          ),
        );
        return;
      }

      final friendlyErr = formatRedmineErrorMessage(e, s);
      final saveOffline = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.submitFailedNetworkTitle),
          content: Text(s.submitFailedNetworkBody(friendlyErr)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.continueEditing),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.moveToOutbox),
            ),
          ],
        ),
      );
      if (saveOffline == true) {
        await _saveToOutbox(errorNote: friendlyErr);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final meta = widget.metadata;
    final trackers =
        meta?.trackersForProject(_projectId) ?? const <RedmineTracker>[];
    final scopedCfs = _scopedCustomFields();
    final nonAttCfs = scopedCfs.where((cf) => !cf.isAttachment).toList();
    final attCfs = scopedCfs.where((cf) => cf.isAttachment).toList();
    final effects = _scriptEngine?.effects;
    final visiblePriorities = (meta != null && effects != null)
        ? effects.filterPriorities(meta.priorities)
        : (meta?.priorities ?? const <RedminePriority>[]);
    final effectivePriorityId = (_priorityId != null &&
            visiblePriorities.any((p) => p.id == _priorityId))
        ? _priorityId
        : null;
    final priorityControlled =
        effects?.isFieldControlled('#issue_priority_id') ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditingDraft ? s.editDraftTitle : s.createIssueTitle),
        actions: [
          if (kDebugMode)
            SiteScriptDebugActionButton(
              serverId: ref.watch(activeServerProvider)?.id ?? '',
              projectId: _projectId,
              trackerId: _trackerId,
              isNewIssue: true,
              scripts: _siteScripts,
              effects: effects,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(14),
          children: [
            // === Step 1: Photo Capture ===
            _StepCard(
              title: s.step1CaptureTitle,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.watermarkLabel, style: const TextStyle(fontSize: 12)),
                  Switch(
                    value: _applyWatermark,
                    onChanged: (v) => setState(() => _applyWatermark = v),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _submitting
                              ? null
                              : () => _capturePhoto(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt, size: 18),
                          label: Text(
                            s.takePhoto,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _submitting
                              ? null
                              : () => _capturePhoto(ImageSource.gallery),
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 18,
                          ),
                          label: Text(
                            s.pickFromGallery,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_photoValidationError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _photoValidationError!,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  if (_photoPaths.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 104,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _photoPaths.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final path = _photoPaths[idx];
                          return Stack(
                            children: [
                              GestureDetector(
                                onTap: () => _annotatePhoto(idx),
                                onLongPress: () => showLocalPhotoPreviewDialog(
                                  context,
                                  path,
                                  title: idx == 0
                                      ? s.asFoundMainPhotoTitle
                                      : s.extraPhotoTitle(idx + 1),
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: LocalPhotoImage(
                                    path: path,
                                    width: 104,
                                    height: 104,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 4,
                                bottom: 4,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black87,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    idx == 0
                                        ? s.mainPhotoBadge
                                        : s.extraPhotoBadge,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 2,
                                top: 2,
                                child: CircleAvatar(
                                  radius: 12,
                                  backgroundColor: Colors.black54,
                                  child: IconButton(
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(
                                      Icons.close,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                    onPressed: () =>
                                        setState(() => _photoPaths.removeAt(idx)),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ],
                  if (attCfs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<int?>(
                      key: ValueKey('photo_cf_${attCfs.map((e) => e.id).join("_")}_$_targetPhotoCfId'),
                      isExpanded: true,
                      initialValue: attCfs.any((c) => c.id == _targetPhotoCfId)
                          ? _targetPhotoCfId
                          : null,
                      decoration: InputDecoration(
                        labelText: s.bindFirstPhotoToCfLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        ...attCfs.map(
                          (cf) => DropdownMenuItem<int?>(
                            value: cf.id,
                            child: Text(
                              '${cf.name} (cf_${cf.id})',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        DropdownMenuItem<int?>(
                          value: null,
                          child: Text(
                            s.uploadAsRegularAttachment,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _targetPhotoCfId = v),
                    ),
                  ] else ...[
                    const SizedBox(height: 8),
                    Text(
                      s.noAttachmentCfHint,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // === Step 2: Voice-to-Text Problem Description ===
            _StepCard(
              title: s.step2DescTitle,
              subtitle: s.step2DescSubtitle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  VoiceTextField(
                    controller: _subjectCtrl,
                    label: s.subjectFieldLabel,
                    hintText: s.subjectFieldHint,
                    maxLines: 2,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? s.subjectRequiredError
                        : null,
                  ),
                  const SizedBox(height: 10),
                  VoiceTextField(
                    controller: _descCtrl,
                    label: s.descFieldLabel(
                      required: _isCoreRequired('description'),
                    ),
                    hintText: s.descFieldHint,
                    maxLines: 4,
                    minLines: 2,
                    validator: _isCoreRequired('description')
                        ? (v) => (v == null || v.trim().isEmpty)
                            ? s.pleaseEnterField(
                                s.descFieldLabel(required: false),
                              )
                            : null
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // === Step 3: Classification & Custom Fields ===
            if (meta != null) ...[
              _StepCard(
                title: s.step3ClassifyTitle,
                subtitle: _loadingFormSchema
                    ? s.loadingFieldSchemaHint
                    : s.step3ClassifySubtitle,
                trailing: _loadingFormSchema
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<int>(
                      isExpanded: true,
                      initialValue: _projectId,
                      decoration: InputDecoration(
                        labelText: s.projectFieldLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      validator: (v) => v == null
                          ? s.pleaseSelectField(
                              s.projectFieldLabel.replaceAll(' *', ''),
                            )
                          : null,
                      items: meta.projects
                          .map(
                            (p) => DropdownMenuItem(
                              value: p.id,
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() => _projectId = v);
                        _initDefaultsForProject(v);
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey('tracker_${_formRevision}_$_projectId'),
                            isExpanded: true,
                            initialValue: _trackerId,
                            decoration: InputDecoration(
                              labelText: s.trackerFieldLabel,
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            validator: trackers.isEmpty
                                ? null
                                : (v) => v == null
                                    ? s.pleaseSelectField(
                                        s.trackerFieldLabel.replaceAll(' *', ''),
                                      )
                                    : null,
                            items: trackers
                                .map(
                                  (t) => DropdownMenuItem(
                                    value: t.id,
                                    child: Text(
                                      t.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              setState(() {
                                _trackerId = v;
                                _priorityManuallyEdited = false;
                                _formSchema = null;
                                final nextCfs = _scopedCustomFields();
                                _targetPhotoCfId =
                                    findAsFoundPictureField(nextCfs)?.id;
                                _rebuildScriptEngineInState(
                                    applyDefaults: true);
                              });
                              _loadLearnedRequiredForCurrentTracker();
                              _loadFormSchemaForCurrentScope();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey(
                              'priority_${_formRevision}_${_projectId}_${_trackerId}_${effectivePriorityId}_${visiblePriorities.map((e) => e.id).join("_")}',
                            ),
                            isExpanded: true,
                            initialValue: effectivePriorityId,
                            decoration: InputDecoration(
                              labelText: s.priorityFieldLabel,
                              border: const OutlineInputBorder(),
                              isDense: true,
                              suffixIcon: priorityControlled
                                  ? const SiteRuleIndicatorIcon()
                                  : null,
                              suffixIconConstraints: priorityControlled
                                  ? const BoxConstraints(
                                      minWidth: 28,
                                      minHeight: 28,
                                    )
                                  : null,
                            ),
                            validator: visiblePriorities.isEmpty
                                ? null
                                : (v) => v == null
                                    ? s.pleaseSelectField(
                                        s.priorityFieldLabel.replaceAll(' *', ''),
                                      )
                                    : null,
                            items: visiblePriorities
                                .map(
                                  (pr) => DropdownMenuItem(
                                    value: pr.id,
                                    child: Text(
                                      pr.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              setState(() {
                                _priorityId = v;
                                _priorityManuallyEdited = true;
                              });
                              _scriptEngine?.onFieldChanged(
                                '#issue_priority_id',
                                '${v ?? ''}',
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    for (final cf in nonAttCfs) ...[
                      const SizedBox(height: 10),
                      _buildCustomFieldInput(cf, s, effects),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // === Step 4: Assignee & Due Date ===
            _StepCard(
              title: s.step4AssignTitle,
              subtitle: s.step4AssignSubtitle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildAssigneePicker(s),
                  const SizedBox(height: 10),
                  _buildDueDatePicker(s),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final days in const [3, 7, 14])
                        ActionChip(
                          label: Text(s.daysQuickChip(days)),
                          visualDensity: VisualDensity.compact,
                          onPressed: _submitting
                              ? null
                              : () {
                                  final target =
                                      DateTime.now().add(Duration(days: days));
                                  final nextDate = DateTime(
                                    target.year,
                                    target.month,
                                    target.day,
                                  );
                                  setState(() => _dueDate = nextDate);
                                  _dueDateFieldKey.currentState
                                      ?.didChange(nextDate);
                                },
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (_submitting)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(_submitProgress)),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 12,
                      ),
                    ),
                    onPressed: _submitting ? null : _handleSaveDraftTap,
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(
                      _isEditingDraft
                          ? s.saveDraftChangesButton
                          : s.saveToOutboxShort,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    onPressed: _submitting ? null : _submitNow,
                    icon: const Icon(Icons.cloud_upload, size: 18),
                    label: Text(
                      s.submitNowButton,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildAssigneePicker(AppStrings s) {
    final pid = _projectId;
    final list = pid == null
        ? const <RedmineIdName>[]
        : (_assigneesByProject[pid] ?? const <RedmineIdName>[]);
    final isRequired = _isCoreRequired('assigned_to_id');

    return FormField<int?>(
      key: ValueKey('assignee_${_formRevision}_$_projectId'),
      initialValue: _assignedToId,
      validator: isRequired
          ? (v) => v == null
              ? s.pleaseSelectField(s.assigneeLabel(required: false))
              : null
          : null,
      builder: (field) {
        Future<void> pickAssignee() async {
          if (pid != null && !_assigneesByProject.containsKey(pid)) {
            await _loadAssigneesForProject(pid);
          }
          if (!mounted) return;
          final latest = pid == null
              ? const <RedmineIdName>[]
              : (_assigneesByProject[pid] ?? const <RedmineIdName>[]);
          if (latest.isEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(s.noAssigneesFoundMsg)),
            );
            return;
          }

          final nameCounts = <String, int>{};
          for (final m in latest) {
            nameCounts[m.name] = (nameCounts[m.name] ?? 0) + 1;
          }
          final labelToMember = <String, RedmineIdName>{};
          final options = <String>[];
          var currentLabel = '';
          for (final m in latest) {
            final label = (nameCounts[m.name] ?? 0) > 1
                ? '${m.name} (#${m.id})'
                : m.name;
            labelToMember[label] = m;
            options.add(label);
            if (m.id == _assignedToId) currentLabel = label;
          }

          final picked = await showSearchablePickerSheet(
            context: context,
            title: s.selectAssigneeTitle,
            options: options,
            currentValue: currentLabel,
          );
          if (picked != null && mounted) {
            if (picked.isEmpty) {
              setState(() {
                _assignedToId = null;
                _assignedToName = '';
              });
              field.didChange(null);
            } else {
              final member = labelToMember[picked];
              if (member != null) {
                setState(() {
                  _assignedToId = member.id;
                  _assignedToName = member.name;
                });
                field.didChange(member.id);
              }
            }
          }
        }

        Widget suffix;
        if (_loadingAssignees) {
          suffix = const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        } else if (_assignedToId != null) {
          suffix = IconButton(
            tooltip: s.clearAssigneeTooltip,
            icon: const Icon(Icons.clear, size: 18),
            onPressed: () {
              setState(() {
                _assignedToId = null;
                _assignedToName = '';
              });
              field.didChange(null);
            },
          );
        } else {
          suffix = const Icon(Icons.arrow_drop_down);
        }

        final displayText = _assignedToName.isNotEmpty
            ? _assignedToName
            : (list.isEmpty
                ? (_loadingAssignees
                    ? s.loadingAssigneesHint
                    : s.tapToPickAssigneeEmpty)
                : s.tapToPickAssigneeCount(list.length));

        return InkWell(
          onTap: _submitting ? null : pickAssignee,
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: s.assigneeLabel(required: isRequired),
              border: const OutlineInputBorder(),
              isDense: true,
              errorText: field.errorText,
              suffixIcon: suffix,
            ),
            child: Text(
              displayText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _assignedToName.isEmpty ? const Color(0xFF94A3B8) : null,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDueDatePicker(AppStrings s) {
    final isRequired = _isCoreRequired('due_date');
    return FormField<DateTime?>(
      key: _dueDateFieldKey,
      initialValue: _dueDate,
      validator: isRequired
          ? (v) => v == null
              ? s.pleaseSelectField(s.dueDateLabel(required: false))
              : null
          : null,
      builder: (field) {
        final effectiveDate = field.value ?? _dueDate;
        final formatted = effectiveDate == null
            ? ''
            : DateFormat('yyyy-MM-dd').format(effectiveDate);

        Future<void> pickDate() async {
          final now = DateTime.now();
          final picked = await showDatePicker(
            context: context,
            initialDate: effectiveDate ?? now.add(const Duration(days: 7)),
            firstDate: DateTime(2020),
            lastDate: DateTime(2035),
          );
          if (picked != null && mounted) {
            setState(() => _dueDate = picked);
            field.didChange(picked);
          }
        }

        return InkWell(
          onTap: _submitting ? null : pickDate,
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: s.dueDateLabel(required: isRequired),
              border: const OutlineInputBorder(),
              isDense: true,
              errorText: field.errorText,
              suffixIcon: effectiveDate != null
                  ? IconButton(
                      tooltip: s.clearDateTooltip,
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () {
                        setState(() => _dueDate = null);
                        field.didChange(null);
                      },
                    )
                  : const Icon(Icons.calendar_today_outlined, size: 18),
            ),
            child: Text(
              formatted.isEmpty ? s.tapToPickDueDateHint : formatted,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: formatted.isEmpty ? const Color(0xFF94A3B8) : null,
              ),
            ),
          ),
        );
      },
    );
  }

  void _onCustomFieldChanged(int cfId, String newValue) {
    final oldVal = _cfValues[cfId] ?? '';
    if (oldVal == newValue) return;

    setState(() {
      _cfValues[cfId] = newValue;
      _textCfCtrls[cfId]?.text = newValue;

      if (_scriptEngine != null) {
        _scriptEngine!.onFieldChanged(
          '#issue_custom_field_values_$cfId',
          newValue,
        );
        final derived = _scriptEngine!.effects.derivedCustomFieldValues;
        for (final entry in derived.entries) {
          final cur = _cfValues[entry.key] ?? _textCfCtrls[entry.key]?.text ?? '';
          if (cur != entry.value) {
            _cfValues[entry.key] = entry.value;
            _textCfCtrls
                .putIfAbsent(entry.key, () => TextEditingController())
                .text = entry.value;
            _formRevision++;
          }
        }
      }
    });
  }

  Widget _buildCustomFieldInput(
    RedmineCustomFieldDef cf,
    AppStrings s,
    SiteScriptEffects? effects,
  ) {
    final isRequired = _isCfRequired(cf);
    final selector = '#issue_custom_field_values_${cf.id}';
    final isControlled = effects?.isFieldControlled(selector) ?? false;

    if (cf.isList && cf.possibleValues.isNotEmpty) {
      final filteredOptions = effects != null
          ? effects.filterCustomFieldOptions(cf.id, cf.possibleValues)
          : cf.possibleValues;
      final currentVal = _cfValues[cf.id] ?? '';
      final optionLabels = <String, String>{
        for (final pv in filteredOptions) pv.value: pv.label,
      };
      return FormField<String>(
        key: ValueKey(
          'cf_${_formRevision}_${_projectId}_${_trackerId}_${cf.id}_${currentVal}_${filteredOptions.length}_${cf.allowCustomValue}',
        ),
        initialValue: currentVal,
        validator: isRequired
            ? (v) => (v == null || v.trim().isEmpty)
                ? s.pleaseSelectField(cf.name)
                : null
            : null,
        builder: (field) {
          final displayedVal = field.value ?? currentVal;
          final displayedText = displayedVal.isEmpty
              ? ''
              : (optionLabels[displayedVal] ?? displayedVal);
          return InkWell(
            onTap: _submitting
                ? null
                : () async {
                    final picked = await showSearchablePickerSheet(
                      context: context,
                      title: cf.name,
                      options: filteredOptions.map((e) => e.value).toList(),
                      optionLabels: optionLabels,
                      currentValue: displayedVal,
                      allowCustomInput: cf.allowCustomValue,
                    );
                    if (picked != null && mounted) {
                      _onCustomFieldChanged(cf.id, picked);
                      field.didChange(picked);
                    }
                  },
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: isRequired ? '${cf.name} *' : cf.name,
                helperText:
                    cf.allowCustomValue ? s.historyFallbackFieldHint : null,
                border: const OutlineInputBorder(),
                isDense: true,
                errorText: field.errorText,
                suffixIcon: isControlled
                    ? const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SiteRuleIndicatorIcon(),
                          Icon(Icons.arrow_drop_down),
                        ],
                      )
                    : const Icon(Icons.arrow_drop_down),
              ),
              child: Text(
                displayedText.isEmpty
                    ? s.pleaseSelectField(cf.name)
                    : displayedText,
                style: TextStyle(
                  color: displayedText.isEmpty ? const Color(0xFF94A3B8) : null,
                ),
              ),
            ),
          );
        },
      );
    }

    final isReadonly =
        effects?.readonlyCustomFieldIds.contains(cf.id) ?? false;
    final ctrl = _textCfCtrls.putIfAbsent(
      cf.id,
      () => TextEditingController(text: _cfValues[cf.id] ?? ''),
    );

    if (isReadonly) {
      return TextFormField(
        controller: ctrl,
        readOnly: true,
        decoration: InputDecoration(
          labelText: isRequired ? '${cf.name} *' : cf.name,
          border: const OutlineInputBorder(),
          isDense: true,
          filled: true,
          fillColor: const Color(0xFFF1F5F9),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isControlled) const SiteRuleIndicatorIcon(),
              const Padding(
                padding: EdgeInsets.only(right: 10, left: 2),
                child: Icon(
                  Icons.lock_outline,
                  size: 18,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ],
          ),
        ),
        validator: isRequired
            ? (v) =>
                (v == null || v.trim().isEmpty) ? s.pleaseEnterField(cf.name) : null
            : null,
      );
    }

    return TextFormField(
      controller: ctrl,
      decoration: InputDecoration(
        labelText: isRequired ? '${cf.name} *' : cf.name,
        border: const OutlineInputBorder(),
        isDense: true,
        suffixIcon: isControlled ? const SiteRuleIndicatorIcon() : null,
      ),
      onChanged: (v) => _onCustomFieldChanged(cf.id, v),
      validator: isRequired
          ? (v) =>
              (v == null || v.trim().isEmpty) ? s.pleaseEnterField(cf.name) : null
          : null,
    );
  }
}

class _StepCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;

  const _StepCard({
    required this.title,
    this.subtitle,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final titleColor = Theme.of(context).colorScheme.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 10),
            child,
          ],
        ),
      ),
    );
  }
}
