import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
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

class EditIssueScreen extends ConsumerStatefulWidget {
  final RedmineIssue issue;
  final RedmineMetadata metadata;
  final IssuePermissions? permissions;

  const EditIssueScreen({
    super.key,
    required this.issue,
    required this.metadata,
    this.permissions,
  });

  @override
  ConsumerState<EditIssueScreen> createState() => _EditIssueScreenState();
}

class _EditIssueScreenState extends ConsumerState<EditIssueScreen> {
  final _formKey = GlobalKey<FormState>();
  final _dueDateFieldKey = GlobalKey<FormFieldState<DateTime?>>();
  final _subjectCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _picker = ImagePicker();
  final Map<int, TextEditingController> _textCfCtrls = {};
  final Map<int, String> _cfValues = {};
  final Map<int, List<RedmineIdName>> _assigneesByProject = {};
  final List<String> _photoPaths = [];

  late int _projectId;
  int? _trackerId;
  int? _statusId;
  int? _priorityId;
  int? _targetPhotoCfId;
  int? _assignedToId;
  String _assignedToName = '';
  DateTime? _startDate;
  DateTime? _dueDate;

  bool _loadingAssignees = false;
  bool _loadingFormSchema = false;
  bool _applyWatermark = false;
  bool _submitting = false;
  String _submitProgress = '';
  LearnedRequiredFields _learnedRequired = const LearnedRequiredFields();
  ProjectFormSchema? _formSchema;
  List<SiteScript> _siteScripts = const [];
  SiteScriptEngine? _scriptEngine;
  int _schemaLoadEpoch = 0;
  int _formRevision = 0;

  @override
  void initState() {
    super.initState();
    _applyWatermark = ref.read(appSettingsProvider).watermarkEnabled;
    final issue = widget.issue;

    _projectId = issue.project.id > 0
        ? issue.project.id
        : (widget.metadata.projects.isNotEmpty
            ? widget.metadata.projects.first.id
            : 0);
    _trackerId = issue.tracker.id > 0 ? issue.tracker.id : null;
    _statusId = issue.status.id > 0 ? issue.status.id : null;
    _priorityId = issue.priority.id > 0 ? issue.priority.id : null;

    _subjectCtrl.text = issue.subject;
    _descCtrl.text = issue.description;
    _assignedToId = issue.assignedTo?.id;
    _assignedToName = issue.assignedTo?.name ?? '';

    if (issue.startDate.trim().isNotEmpty) {
      _startDate = DateTime.tryParse(issue.startDate.trim());
    }
    if (issue.dueDate.trim().isNotEmpty) {
      _dueDate = DateTime.tryParse(issue.dueDate.trim());
    }

    for (final cf in issue.customFields) {
      if (cf.id > 0 && cf.value.trim().isNotEmpty) {
        _cfValues[cf.id] = cf.value.trim();
      }
    }

    _formSchema = widget.permissions?.editFormSchema;

    final scoped = _scopedCustomFields();
    final closedCf = findClosedPictureField(scoped);
    final asFoundCf = findAsFoundPictureField(scoped);
    _targetPhotoCfId = asFoundCf?.id ?? closedCf?.id;

    if (_projectId > 0) {
      _initSiteScriptsFromPermissionsOrDb();
      _loadLearnedRequiredForCurrentTracker();
      if (_formSchema == null || !_formSchema!.isAuthoritative) {
        _loadFormSchemaForCurrentScope();
      }
      _loadAssigneesForProject(_projectId);
    }
  }

  Future<void> _initSiteScriptsFromPermissionsOrDb() async {
    final server = ref.read(activeServerProvider);
    final serverId = server?.id ?? '';
    final permScripts = (widget.permissions?.inlineScripts.isNotEmpty ?? false)
        ? widget.permissions!.inlineScripts
        : (widget.permissions?.editFormSchema?.inlineScripts ?? const <String>[]);
    debugPrint(
      '[SiteScript] EditIssue #${widget.issue.id} (project=$_projectId): '
      'issuePageScripts=${permScripts.length}',
    );
    if (permScripts.isNotEmpty) {
      final analyzed = SiteScriptEngine.analyzeScripts(
        serverId: serverId,
        projectId: _projectId,
        rawSources: permScripts,
      );
      if (mounted) {
        setState(() {
          _siteScripts = analyzed;
          _rebuildScriptEngineInState();
        });
      }
      return;
    }

    if (server != null) {
      final cached =
          await ref.read(appDatabaseProvider).loadSiteScripts(server.id, _projectId);
      debugPrint(
        '[SiteScript] EditIssue #${widget.issue.id} (project=$_projectId): '
        'fallbackCachedScripts=${cached.length}',
      );
      if (mounted && cached.isNotEmpty) {
        setState(() {
          _siteScripts = cached;
          _rebuildScriptEngineInState();
        });
      }
    }
  }

  @override
  void dispose() {
    _subjectCtrl.dispose();
    _descCtrl.dispose();
    _notesCtrl.dispose();
    for (final c in _textCfCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<RedmineCustomFieldDef> _scopedCustomFields() {
    final base = widget.metadata.customFieldsForProjectAndTracker(
      projectId: _projectId > 0 ? _projectId : null,
      trackerId: _trackerId,
    );
    var merged = mergeCustomFieldsWithSchema(base, _formSchema);

    // Ensure any custom field already present on the issue is still editable
    final existingIds = merged.map((c) => c.id).toSet();
    final extras = <RedmineCustomFieldDef>[];
    for (final cf in widget.issue.customFields) {
      if (cf.id <= 0 || existingIds.contains(cf.id)) continue;
      final fromAll = widget.metadata.customFields
          .cast<RedmineCustomFieldDef?>()
          .firstWhere((d) => d?.id == cf.id, orElse: () => null);
      if (fromAll != null) {
        extras.add(fromAll);
      } else {
        final looksLikePic = RegExp(
          r'picture|photo|image|附件|照片',
          caseSensitive: false,
        ).hasMatch(cf.name);
        extras.add(
          RedmineCustomFieldDef(
            id: cf.id,
            name: cf.name.isEmpty ? 'cf_${cf.id}' : cf.name,
            fieldFormat: looksLikePic ? 'attachment' : 'string',
          ),
        );
      }
    }
    if (extras.isNotEmpty) {
      merged = [...merged, ...extras];
    }
    return merged;
  }

  bool _isCustomFieldRequired(RedmineCustomFieldDef cf) {
    return cf.isRequired || _learnedRequired.customFieldIds.contains(cf.id);
  }

  bool _isCoreRequired(String key) {
    return _learnedRequired.coreFields.contains(key) ||
        (_formSchema?.requiredCoreFields.contains(key) ?? false);
  }

  TextEditingController _controllerForCf(RedmineCustomFieldDef cf) {
    return _textCfCtrls.putIfAbsent(
      cf.id,
      () => TextEditingController(text: _cfValues[cf.id] ?? ''),
    );
  }

  List<RedmineIdName> _availableStatuses() {
    final permsStatuses = widget.permissions?.allowedStatuses ?? const [];
    final issueStatuses = widget.issue.allowedStatuses;
    final list = <RedmineIdName>[];
    final seen = <int>{};

    void addIfMissing(int id, String name) {
      if (id > 0 && seen.add(id)) {
        list.add(RedmineIdName(id: id, name: name.isEmpty ? '#$id' : name));
      }
    }

    if (permsStatuses.isNotEmpty) {
      for (final st in permsStatuses) {
        addIfMissing(st.id, st.name);
      }
    } else if (issueStatuses.isNotEmpty) {
      for (final st in issueStatuses) {
        addIfMissing(st.id, st.name);
      }
    } else {
      for (final st in widget.metadata.statuses) {
        addIfMissing(st.id, st.name);
      }
    }

    // Always ensure the issue's current status is selectable
    if (widget.issue.status.id > 0) {
      addIfMissing(widget.issue.status.id, widget.issue.status.name);
    }
    return list;
  }

  List<RedmineTracker> _availableTrackers() {
    final trackers = List<RedmineTracker>.from(
      widget.metadata.trackersForProject(_projectId > 0 ? _projectId : null),
    );
    if (_trackerId != null &&
        _trackerId! > 0 &&
        !trackers.any((t) => t.id == _trackerId)) {
      final fallbackName = _trackerId == widget.issue.tracker.id
          ? widget.issue.tracker.name
          : '#$_trackerId';
      trackers.add(RedmineTracker(id: _trackerId!, name: fallbackName));
    }
    return trackers;
  }

  List<RedminePriority> _availablePriorities() {
    final priorities = List<RedminePriority>.from(widget.metadata.priorities);
    if (_priorityId != null &&
        _priorityId! > 0 &&
        !priorities.any((p) => p.id == _priorityId)) {
      final fallbackName = _priorityId == widget.issue.priority.id
          ? widget.issue.priority.name
          : '#$_priorityId';
      priorities.add(RedminePriority(id: _priorityId!, name: fallbackName));
    }
    return priorities;
  }

  Future<void> _loadLearnedRequiredForCurrentTracker() async {
    final server = ref.read(activeServerProvider);
    if (server == null || _projectId <= 0) return;
    final learned = await ref
        .read(appDatabaseProvider)
        .loadLearnedRequiredFields(server.id, _projectId, _trackerId);
    if (!mounted) return;
    setState(() => _learnedRequired = learned);
  }

  Future<void> _loadFormSchemaForCurrentScope() async {
    if (_projectId <= 0) return;
    final epoch = ++_schemaLoadEpoch;
    final server = ref.read(activeServerProvider);
    final db = ref.read(appDatabaseProvider);
    final needsNonAdminHint = !widget.metadata.hasAuthoritativeCustomFields;

    if (server != null) {
      final cached =
          await db.loadProjectFormSchema(server.id, _projectId, _trackerId);
      final cachedScripts = await db.loadSiteScripts(server.id, _projectId);
      if (!mounted || epoch != _schemaLoadEpoch) return;
      final initialScripts = cachedScripts.isNotEmpty
          ? cachedScripts
          : ((cached != null && cached.inlineScripts.isNotEmpty)
              ? SiteScriptEngine.analyzeScripts(
                  serverId: server.id,
                  projectId: _projectId,
                  rawSources: cached.inlineScripts,
                )
              : const <SiteScript>[]);
      if ((cached != null && !cached.isEmpty) || initialScripts.isNotEmpty) {
        setState(() {
          if (cached != null && !cached.isEmpty) {
            _formSchema = cached;
            _syncTargetPhotoCf();
          }
          if (_siteScripts.isEmpty && initialScripts.isNotEmpty) {
            _siteScripts = initialScripts;
          }
          _rebuildScriptEngineInState();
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
        projectId: _projectId,
        trackerId: _trackerId,
      );
      if (!mounted || epoch != _schemaLoadEpoch) return;
      if (!fresh.isEmpty) {
        final keepExisting =
            (_formSchema?.isAuthoritative ?? false) && !fresh.isAuthoritative;
        if (!keepExisting) {
          List<SiteScript>? analyzedScripts;
          if (fresh.isAuthoritative && fresh.inlineScripts.isNotEmpty && server != null) {
            analyzedScripts = SiteScriptEngine.analyzeScripts(
              serverId: server.id,
              projectId: _projectId,
              rawSources: fresh.inlineScripts,
            );
            await db.replaceSiteScripts(server.id, _projectId, analyzedScripts);
          }
          if (server != null) {
            await db.saveProjectFormSchema(
                server.id, _projectId, _trackerId, fresh);
          }
          if (!mounted || epoch != _schemaLoadEpoch) return;
          setState(() {
            _formSchema = fresh;
            _syncTargetPhotoCf();
            if (analyzedScripts != null && analyzedScripts.isNotEmpty) {
              _siteScripts = analyzedScripts;
            }
            _rebuildScriptEngineInState();
          });
        }
      }
    } catch (_) {
      // Offline / error: gracefully keep existing schema
    } finally {
      if (mounted && epoch == _schemaLoadEpoch) {
        setState(() => _loadingFormSchema = false);
      }
    }
  }

  void _syncTargetPhotoCf() {
    final scoped = _scopedCustomFields();
    final attIds = scoped.where((c) => c.isAttachment).map((c) => c.id).toSet();
    if (_targetPhotoCfId != null && !attIds.contains(_targetPhotoCfId)) {
      _targetPhotoCfId =
          findAsFoundPictureField(scoped)?.id ?? findClosedPictureField(scoped)?.id;
    } else if (_targetPhotoCfId == null && attIds.isNotEmpty) {
      _targetPhotoCfId =
          findAsFoundPictureField(scoped)?.id ?? findClosedPictureField(scoped)?.id;
    }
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
      // Keep graceful empty list
    } finally {
      if (mounted) setState(() => _loadingAssignees = false);
    }
  }

  String _currentProjectName() {
    return widget.metadata.projects
            .cast<RedmineProject?>()
            .firstWhere((p) => p?.id == _projectId, orElse: () => null)
            ?.name ??
        widget.issue.project.name;
  }

  String _findFirstMatchingCfValue(RegExp pattern) {
    for (final cf in _scopedCustomFields()) {
      if (pattern.hasMatch(cf.name)) {
        final v = (_textCfCtrls[cf.id]?.text ?? _cfValues[cf.id] ?? '').trim();
        if (v.isNotEmpty) return v;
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
          projectName: _currentProjectName(),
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
      setState(() => _photoPaths.add(finalPath));
    }
  }

  Future<void> _annotatePhoto(int index) async {
    final path = _photoPaths[index];
    final edited = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PhotoAnnotateScreen(
          imagePath: path,
          projectName: _currentProjectName(),
          unitName: _findFirstMatchingCfValue(
            RegExp(r'unit|area|单元|区域', caseSensitive: false),
          ),
          discipline: _findFirstMatchingCfValue(
            RegExp(r'discipline|专业', caseSensitive: false),
          ),
        ),
      ),
    );
    if (edited != null && mounted) {
      setState(() => _photoPaths[index] = edited);
    }
  }

  Future<void> _pickDate({
    required DateTime? current,
    required ValueChanged<DateTime> onPicked,
  }) async {
    final now = DateTime.now();
    final initial = current ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 10),
    );
    if (picked != null && mounted) {
      onPicked(picked);
    }
  }

  Future<void> _pickAssignee(AppStrings s) async {
    if (_projectId <= 0) return;
    if (!_assigneesByProject.containsKey(_projectId)) {
      await _loadAssigneesForProject(_projectId);
    }
    if (!mounted) return;

    final members = List<RedmineIdName>.from(
      _assigneesByProject[_projectId] ?? const <RedmineIdName>[],
    );
    final currentUser = widget.metadata.user;
    if (currentUser != null &&
        currentUser.id > 0 &&
        !members.any((m) => m.id == currentUser.id)) {
      members.insert(
        0,
        RedmineIdName(id: currentUser.id, name: currentUser.displayName),
      );
    }
    if (_assignedToId != null &&
        _assignedToId! > 0 &&
        !members.any((m) => m.id == _assignedToId)) {
      members.insert(
        0,
        RedmineIdName(
          id: _assignedToId!,
          name: _assignedToName.isNotEmpty ? _assignedToName : '#$_assignedToId',
        ),
      );
    }

    if (members.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.noAssigneesFoundMsg)),
      );
      return;
    }

    final nameCounts = <String, int>{};
    for (final m in members) {
      nameCounts[m.name] = (nameCounts[m.name] ?? 0) + 1;
    }
    final labelToMember = <String, RedmineIdName>{};
    final options = <String>[];
    var currentLabel = '';
    for (final m in members) {
      final label =
          (nameCounts[m.name] ?? 0) > 1 ? '${m.name} (#${m.id})' : m.name;
      labelToMember[label] = m;
      options.add(label);
      if (m.id == _assignedToId) currentLabel = label;
    }

    final result = await showSearchablePickerSheet(
      context: context,
      title: s.selectAssigneeTitle,
      currentValue: currentLabel,
      options: options,
    );
    if (result == null || !mounted) return;
    if (result.isEmpty) {
      setState(() {
        _assignedToId = null;
        _assignedToName = '';
      });
      return;
    }
    final picked = labelToMember[result];
    if (picked == null) return;
    setState(() {
      _assignedToId = picked.id;
      _assignedToName = picked.name;
    });
  }

  Map<String, dynamic> _buildFieldsPayload() {
    final nonAttCfs = _scopedCustomFields().where((c) => !c.isAttachment);
    final cfPayload = <Map<String, dynamic>>[];

    for (final cf in nonAttCfs) {
      final val = (_cfValues[cf.id] ?? '').trim();
      final hadPrev = (widget.issue.customFieldValue(cf.id) ?? '').isNotEmpty;
      if (val.isNotEmpty) {
        cfPayload.add({'id': cf.id, 'value': val});
      } else if (hadPrev) {
        // Explicitly clear a previously populated custom field
        cfPayload.add({'id': cf.id, 'value': ''});
      }
    }

    final startStr =
        _startDate != null ? DateFormat('yyyy-MM-dd').format(_startDate!) : '';
    final dueStr =
        _dueDate != null ? DateFormat('yyyy-MM-dd').format(_dueDate!) : '';

    final fields = <String, dynamic>{
      'subject': _subjectCtrl.text.trim(),
      'description': _descCtrl.text.trim(),
      if (_projectId > 0) 'project_id': _projectId,
      if (_trackerId != null && _trackerId! > 0) 'tracker_id': _trackerId,
      if (_statusId != null && _statusId! > 0) 'status_id': _statusId,
      if (_priorityId != null && _priorityId! > 0) 'priority_id': _priorityId,
      if (_assignedToId != null && _assignedToId! > 0)
        'assigned_to_id': _assignedToId
      else if (widget.issue.assignedTo != null)
        'assigned_to_id': '',
      if (startStr.isNotEmpty || widget.issue.startDate.trim().isNotEmpty)
        'start_date': startStr,
      if (dueStr.isNotEmpty || widget.issue.dueDate.trim().isNotEmpty)
        'due_date': dueStr,
      if (_notesCtrl.text.trim().isNotEmpty) 'notes': _notesCtrl.text.trim(),
      if (cfPayload.isNotEmpty) 'custom_fields': cfPayload,
    };

    return fields;
  }

  List<String> _collectMissingRequired(AppStrings s) {
    final missing = <String>[];
    if (_subjectCtrl.text.trim().isEmpty) {
      missing.add(s.subjectFieldLabel.replaceAll(' *', ''));
    }
    if (_isCoreRequired('description') && _descCtrl.text.trim().isEmpty) {
      missing.add(s.descFieldLabel(required: false));
    }
    for (final cf in _scopedCustomFields()) {
      if (cf.isAttachment) continue;
      final val = (_textCfCtrls[cf.id]?.text ?? _cfValues[cf.id] ?? '').trim();
      if (_isCustomFieldRequired(cf) && val.isEmpty) {
        missing.add(cf.name);
      }
    }
    if (_isCoreRequired('assigned_to_id') && _assignedToId == null) {
      missing.add(s.assigneeLabel(required: false));
    }
    if (_isCoreRequired('due_date') && _dueDate == null) {
      missing.add(s.dueDateLabel(required: false));
    }
    return missing;
  }

  bool _validateForm(AppStrings s) {
    final formValid = _formKey.currentState?.validate() ?? false;
    final missing = _collectMissingRequired(s);
    if (!formValid || missing.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            missing.isNotEmpty
                ? s.missingRequiredSummary(missing)
                : s.validationFailedDialogTitle,
          ),
        ),
      );
      return false;
    }
    return true;
  }

  Map<String, String> _currentFormValuesMap() {
    final map = <String, String>{
      '#issue_tracker_id': '${_trackerId ?? ''}',
      '#issue_priority_id': '${_priorityId ?? ''}',
      '#issue_status_id': '${_statusId ?? ''}',
      '#issue_assigned_to_id': '${_assignedToId ?? ''}',
      '#issue_subject': _subjectCtrl.text,
      '#issue_description': _descCtrl.text,
      '#issue_start_date': _startDate != null
          ? DateFormat('yyyy-MM-dd').format(_startDate!)
          : '',
      '#issue_due_date':
          _dueDate != null ? DateFormat('yyyy-MM-dd').format(_dueDate!) : '',
    };
    for (final cf in _scopedCustomFields()) {
      if (cf.isAttachment) continue;
      map['#issue_custom_field_values_${cf.id}'] =
          (_textCfCtrls[cf.id]?.text ?? _cfValues[cf.id] ?? '').trim();
    }
    return map;
  }

  VirtualForm _buildVirtualFormSnapshot() {
    final priorities = _availablePriorities();
    final statuses = _availableStatuses();
    final fields = <String, VirtualField>{
      '#issue_tracker_id': VirtualField(
        selector: '#issue_tracker_id',
        value: '${_trackerId ?? ''}',
      ),
      '#issue_priority_id': VirtualField(
        selector: '#issue_priority_id',
        value: '${_priorityId ?? ''}',
        options: priorities
            .map((p) => VirtualOption(value: '${p.id}', label: p.name))
            .toList(),
      ),
      '#issue_status_id': VirtualField(
        selector: '#issue_status_id',
        value: '${_statusId ?? ''}',
        options: statuses
            .map((st) => VirtualOption(value: '${st.id}', label: st.name))
            .toList(),
      ),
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
      '#issue_start_date': VirtualField(
        selector: '#issue_start_date',
        value: _startDate != null
            ? DateFormat('yyyy-MM-dd').format(_startDate!)
            : '',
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
        value: _textCfCtrls[cf.id]?.text ?? _cfValues[cf.id] ?? '',
        options: opts,
      );
    }

    return VirtualForm(isNewIssue: false, fields: fields);
  }

  void _rebuildScriptEngineInState() {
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
    final priorities = _availablePriorities();
    final visiblePriorities = eff.filterPriorities(priorities);
    if (_priorityId != null &&
        visiblePriorities.isNotEmpty &&
        !visiblePriorities.any((p) => p.id == _priorityId)) {
      _priorityId = null;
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

  Future<void> _submit() async {
    final s = AppStrings.of(context);
    if (!_validateForm(s)) return;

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
    final server = ref.read(activeServerProvider);
    if (client == null) return;

    setState(() {
      _submitting = true;
      _submitProgress = s.savingIssueChanges;
    });

    try {
      final uploaded = <UploadedFileToken>[];
      for (var i = 0; i < _photoPaths.length; i++) {
        if (mounted) {
          setState(
            () => _submitProgress =
                s.uploadingPhotoProgress(i + 1, _photoPaths.length),
          );
        }
        final path = _photoPaths[i];
        final token = await client.uploadFile(path, p.basename(path));
        uploaded.add(token);
      }

      if (mounted) {
        setState(() => _submitProgress = s.savingIssueChanges);
      }

      await client.updateIssue(
        issueId: widget.issue.id,
        fields: _buildFieldsPayload(),
        uploadedPhotos: uploaded,
        targetPhotoCfId: uploaded.isNotEmpty ? _targetPhotoCfId : null,
      );

      if (_photoPaths.isNotEmpty) {
        await LocalFileStore.deleteAll(_photoPaths);
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.issueUpdatedMsg(widget.issue.id))),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;

      final valErr = tryExtractRedmineValidationError(e);
      if (valErr != null) {
        final newlyLearned = extractRequiredFieldsFromErrors(
          valErr.errors,
          _scopedCustomFields(),
        );
        if (!newlyLearned.isEmpty) {
          final merged = _learnedRequired.merge(newlyLearned);
          if (server != null && _projectId > 0) {
            await ref.read(appDatabaseProvider).saveLearnedRequiredFields(
                  server.id,
                  _projectId,
                  _trackerId,
                  merged,
                );
          }
          if (mounted) {
            setState(() => _learnedRequired = merged);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _formKey.currentState?.validate();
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

      if (isRedmineForbiddenError(e)) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(s.editPermissionDeniedTitle),
            content: Text(s.editPermissionDeniedBody),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(s.confirm),
              ),
            ],
          ),
        );
        return;
      }

      final friendlyErr = formatRedmineErrorMessage(e, s);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.editFailedTitle),
          content: Text(friendlyErr),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.backToEdit),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final projects = widget.metadata.projects;
    final trackers = _availableTrackers();
    final statuses = _availableStatuses();
    final priorities = _availablePriorities();
    final scopedCfs = _scopedCustomFields();
    final nonAttCfs = scopedCfs.where((c) => !c.isAttachment).toList();
    final attCfs = scopedCfs.where((c) => c.isAttachment).toList();

    final effects = _scriptEngine?.effects;
    final visiblePriorities = effects != null
        ? effects.filterPriorities(priorities)
        : priorities;
    final effectivePriorityId = (_priorityId != null &&
            visiblePriorities.any((p) => p.id == _priorityId))
        ? _priorityId
        : null;
    final priorityControlled =
        effects?.isFieldControlled('#issue_priority_id') ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.editIssueTitle(widget.issue.id)),
        actions: [
          if (kDebugMode)
            SiteScriptDebugActionButton(
              serverId: ref.watch(activeServerProvider)?.id ?? '',
              projectId: _projectId,
              trackerId: _trackerId,
              isNewIssue: false,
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
            // === Section 1: Subject & Description ===
            _EditStepCard(
              title: s.editSectionBasicTitle,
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
                    maxLines: 5,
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

            // === Section 2: Status, Classification & Custom Fields ===
            _EditStepCard(
              title: s.editSectionClassifyTitle,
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
                  if (projects.isNotEmpty) ...[
                    DropdownButtonFormField<int>(
                      key: ValueKey('edit_proj_$_projectId'),
                      isExpanded: true,
                      initialValue:
                          projects.any((p) => p.id == _projectId) ? _projectId : null,
                      decoration: InputDecoration(
                        labelText: s.projectFieldLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: projects
                          .map(
                            (p) => DropdownMenuItem<int>(
                              value: p.id,
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _submitting
                          ? null
                          : (v) {
                              if (v == null || v == _projectId) return;
                              final newTrackers =
                                  widget.metadata.trackersForProject(v);
                              setState(() {
                                _projectId = v;
                                if (_trackerId == null ||
                                    !newTrackers.any((t) => t.id == _trackerId)) {
                                  _trackerId = newTrackers.isNotEmpty
                                      ? newTrackers.first.id
                                      : null;
                                }
                                _formSchema = null;
                                _siteScripts = const [];
                                _scriptEngine = null;
                                _formRevision++;
                              });
                              _loadLearnedRequiredForCurrentTracker();
                              _loadFormSchemaForCurrentScope();
                              _loadAssigneesForProject(v);
                            },
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (statuses.isNotEmpty) ...[
                    DropdownButtonFormField<int>(
                      key: ValueKey('edit_status_$_statusId'),
                      isExpanded: true,
                      initialValue: statuses.any((st) => st.id == _statusId)
                          ? _statusId
                          : statuses.first.id,
                      decoration: InputDecoration(
                        labelText: s.statusLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: statuses
                          .map(
                            (st) => DropdownMenuItem<int>(
                              value: st.id,
                              child: Text(
                                st.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: _submitting
                          ? null
                          : (v) => setState(() => _statusId = v),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      if (trackers.isNotEmpty)
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey(
                              'edit_tracker_${_projectId}_$_trackerId',
                            ),
                            isExpanded: true,
                            initialValue:
                                trackers.any((t) => t.id == _trackerId)
                                    ? _trackerId
                                    : trackers.first.id,
                            decoration: InputDecoration(
                              labelText: s.trackerFieldLabel,
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: trackers
                                .map(
                                  (t) => DropdownMenuItem<int>(
                                    value: t.id,
                                    child: Text(
                                      t.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: _submitting
                                ? null
                                : (v) {
                                    if (v == null || v == _trackerId) return;
                                    setState(() {
                                      _trackerId = v;
                                      _formSchema = null;
                                      _formRevision++;
                                      _rebuildScriptEngineInState();
                                    });
                                    _loadLearnedRequiredForCurrentTracker();
                                    _loadFormSchemaForCurrentScope();
                                  },
                          ),
                        ),
                      if (trackers.isNotEmpty && visiblePriorities.isNotEmpty)
                        const SizedBox(width: 10),
                      if (visiblePriorities.isNotEmpty)
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            key: ValueKey(
                              'edit_priority_${_projectId}_${_trackerId}_${effectivePriorityId}_${visiblePriorities.map((e) => e.id).join("_")}',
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
                            items: visiblePriorities
                                .map(
                                  (p) => DropdownMenuItem<int>(
                                    value: p.id,
                                    child: Text(
                                      p.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: _submitting
                                ? null
                                : (v) {
                                    setState(() => _priorityId = v);
                                    _scriptEngine?.onFieldChanged(
                                      '#issue_priority_id',
                                      '${v ?? ''}',
                                    );
                                  },
                          ),
                        ),
                    ],
                  ),
                  if (nonAttCfs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    for (final cf in nonAttCfs) ...[
                      _buildDynamicCustomField(cf, s, effects),
                      const SizedBox(height: 10),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),

            // === Section 3: Assignment & Schedule ===
            _EditStepCard(
              title: s.editSectionAssignTitle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FormField<int?>(
                    key: ValueKey(
                      'edit_assignee_${_projectId}_${_assignedToId}_$_formRevision',
                    ),
                    initialValue: _assignedToId,
                    validator: (_) => _isCoreRequired('assigned_to_id') &&
                            _assignedToId == null
                        ? s.pleaseSelectField(s.assigneeLabel(required: false))
                        : null,
                    builder: (field) {
                      final hasVal = _assignedToId != null;
                      final displayName = _assignedToName.isNotEmpty
                          ? _assignedToName
                          : (hasVal ? '#$_assignedToId' : '');
                      final assigneeList = _assigneesByProject[_projectId] ??
                          const <RedmineIdName>[];
                      final placeholder = assigneeList.isEmpty
                          ? (_loadingAssignees
                              ? s.loadingAssigneesHint
                              : s.tapToPickAssigneeEmpty)
                          : s.tapToPickAssigneeCount(assigneeList.length);
                      return InkWell(
                        onTap: _submitting ? null : () => _pickAssignee(s),
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: s.assigneeLabel(
                              required: _isCoreRequired('assigned_to_id'),
                            ),
                            border: const OutlineInputBorder(),
                            isDense: true,
                            errorText: field.errorText,
                            suffixIcon: _loadingAssignees
                                ? const Padding(
                                    padding: EdgeInsets.all(10),
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : (hasVal
                                    ? IconButton(
                                        tooltip: s.clearAssigneeTooltip,
                                        icon: const Icon(Icons.clear, size: 18),
                                        onPressed: _submitting
                                            ? null
                                            : () {
                                                setState(() {
                                                  _assignedToId = null;
                                                  _assignedToName = '';
                                                });
                                                field.didChange(null);
                                              },
                                      )
                                    : const Icon(Icons.arrow_drop_down)),
                          ),
                          child: Text(
                            hasVal ? displayName : placeholder,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: hasVal
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: _submitting
                        ? null
                        : () => _pickDate(
                              current: _startDate,
                              onPicked: (d) => setState(() => _startDate = d),
                            ),
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: s.startDateLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                        suffixIcon: _startDate != null
                            ? IconButton(
                                tooltip: s.clearDateTooltip,
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: _submitting
                                    ? null
                                    : () => setState(() => _startDate = null),
                              )
                            : const Icon(Icons.calendar_today, size: 18),
                      ),
                      child: Text(
                        _startDate != null
                            ? DateFormat('yyyy-MM-dd').format(_startDate!)
                            : s.selectStartDateHint,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _startDate != null
                              ? const Color(0xFF0F172A)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  FormField<DateTime?>(
                    key: _dueDateFieldKey,
                    initialValue: _dueDate,
                    validator: (_) =>
                        _isCoreRequired('due_date') && _dueDate == null
                            ? s.pleaseSelectField(s.dueDateLabel(required: false))
                            : null,
                    builder: (field) => InkWell(
                      onTap: _submitting
                          ? null
                          : () => _pickDate(
                                current: _dueDate,
                                onPicked: (d) {
                                  setState(() => _dueDate = d);
                                  field.didChange(d);
                                },
                              ),
                      child: InputDecorator(
                        decoration: InputDecoration(
                          labelText: s.dueDateLabel(
                            required: _isCoreRequired('due_date'),
                          ),
                          border: const OutlineInputBorder(),
                          isDense: true,
                          errorText: field.errorText,
                          suffixIcon: _dueDate != null
                              ? IconButton(
                                  tooltip: s.clearDateTooltip,
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: _submitting
                                      ? null
                                      : () {
                                          setState(() => _dueDate = null);
                                          field.didChange(null);
                                        },
                                )
                              : const Icon(Icons.calendar_today, size: 18),
                        ),
                        child: Text(
                          _dueDate != null
                              ? DateFormat('yyyy-MM-dd').format(_dueDate!)
                              : s.tapToPickDueDateHint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _dueDate != null
                                ? const Color(0xFF0F172A)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // === Section 4: Notes & New Photos ===
            _EditStepCard(
              title: s.editSectionNotesPhotosTitle,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.watermarkLabel, style: const TextStyle(fontSize: 12)),
                  Switch(
                    value: _applyWatermark,
                    onChanged: _submitting
                        ? null
                        : (v) => setState(() => _applyWatermark = v),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  VoiceTextField(
                    controller: _notesCtrl,
                    label: s.editNotesFieldLabel,
                    hintText: s.editNotesFieldHint,
                    maxLines: 4,
                    minLines: 2,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    s.editPhotoHint,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 8),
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
                                      ? s.mainPhotoBadge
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
                                    onPressed: () => setState(
                                        () => _photoPaths.removeAt(idx)),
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
                      key: ValueKey(
                        'edit_photo_cf_${attCfs.map((e) => e.id).join("_")}_$_targetPhotoCfId',
                      ),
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
                      onChanged: _submitting
                          ? null
                          : (v) => setState(() => _targetPhotoCfId = v),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
          ),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.save_outlined, size: 18),
              label: Text(
                _submitting ? _submitProgress : s.saveIssueChangesBtn,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ),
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

  Widget _buildDynamicCustomField(
    RedmineCustomFieldDef cf,
    AppStrings s,
    SiteScriptEffects? effects,
  ) {
    final isRequired = _isCustomFieldRequired(cf);
    final label = '${cf.name}${isRequired ? ' *' : ''}';
    final currentVal = _cfValues[cf.id] ?? '';
    final selector = '#issue_custom_field_values_${cf.id}';
    final isControlled = effects?.isFieldControlled(selector) ?? false;

    if (cf.isList && cf.possibleValues.isNotEmpty) {
      final filteredOptions = effects != null
          ? effects.filterCustomFieldOptions(cf.id, cf.possibleValues)
          : cf.possibleValues;
      final optionLabels = <String, String>{
        for (final pv in filteredOptions) pv.value: pv.label,
      };
      final matchedLabel = currentVal.isEmpty
          ? ''
          : (optionLabels[currentVal] ?? currentVal);

      return FormField<String>(
        key: ValueKey(
          'edit_cf_list_${cf.id}_${currentVal}_${filteredOptions.length}_$_formRevision',
        ),
        initialValue: currentVal,
        validator: (_) => (isRequired && (_cfValues[cf.id] ?? '').trim().isEmpty)
            ? s.pleaseSelectField(cf.name)
            : null,
        builder: (field) => InkWell(
          onTap: _submitting
              ? null
              : () async {
                  final picked = await showSearchablePickerSheet(
                    context: context,
                    title: cf.name,
                    currentValue: _cfValues[cf.id] ?? '',
                    allowCustomInput: cf.allowCustomValue,
                    options: filteredOptions.map((e) => e.value).toList(),
                    optionLabels: optionLabels,
                  );
                  if (picked != null && mounted) {
                    _onCustomFieldChanged(cf.id, picked);
                    field.didChange(picked);
                  }
                },
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              helperText: cf.allowCustomValue ? s.historyFallbackFieldHint : null,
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
              matchedLabel.isEmpty ? s.pleaseSelectField(cf.name) : matchedLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: matchedLabel.isEmpty
                    ? const Color(0xFF64748B)
                    : const Color(0xFF0F172A),
              ),
            ),
          ),
        ),
      );
    }

    if (cf.fieldFormat == 'bool') {
      final checked = currentVal == '1' || currentVal.toLowerCase() == 'true';
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: checked,
        onChanged: _submitting
            ? null
            : (v) {
                final strVal = v ? '1' : '0';
                _onCustomFieldChanged(cf.id, strVal);
              },
      );
    }

    if (cf.fieldFormat == 'date') {
      return FormField<String>(
        key: ValueKey('edit_cf_date_${cf.id}_${currentVal}_$_formRevision'),
        initialValue: currentVal,
        validator: (_) => (isRequired && (_cfValues[cf.id] ?? '').trim().isEmpty)
            ? s.pleaseSelectField(cf.name)
            : null,
        builder: (field) => InkWell(
          onTap: _submitting
              ? null
              : () => _pickDate(
                    current: DateTime.tryParse(currentVal),
                    onPicked: (d) {
                      final fmt = DateFormat('yyyy-MM-dd').format(d);
                      _onCustomFieldChanged(cf.id, fmt);
                      field.didChange(fmt);
                    },
                  ),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              border: const OutlineInputBorder(),
              isDense: true,
              errorText: field.errorText,
              suffixIcon: currentVal.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: _submitting
                          ? null
                          : () {
                              _onCustomFieldChanged(cf.id, '');
                              field.didChange('');
                            },
                    )
                  : const Icon(Icons.calendar_today, size: 18),
            ),
            child: Text(
              currentVal.isEmpty ? s.pleaseSelectField(cf.name) : currentVal,
              style: TextStyle(
                color: currentVal.isEmpty
                    ? const Color(0xFF64748B)
                    : const Color(0xFF0F172A),
              ),
            ),
          ),
        ),
      );
    }

    final isReadonly =
        effects?.readonlyCustomFieldIds.contains(cf.id) ?? false;
    final ctrl = _controllerForCf(cf);
    if (ctrl.text != currentVal) {
      ctrl.text = currentVal;
    }

    if (isReadonly) {
      return TextFormField(
        controller: ctrl,
        readOnly: true,
        maxLines: cf.fieldFormat == 'text' ? 3 : 1,
        decoration: InputDecoration(
          labelText: label,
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
      enabled: !_submitting,
      maxLines: cf.fieldFormat == 'text' ? 3 : 1,
      keyboardType: (cf.fieldFormat == 'int' || cf.fieldFormat == 'float')
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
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

class _EditStepCard extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;

  const _EditStepCard({
    required this.title,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  trailing!,
                ],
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
