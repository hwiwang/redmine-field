import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../../data/api/redmine_api_client.dart';
import '../../data/models/redmine_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../services/photo_processor.dart';
import '../../utils/redmine_validation_helper.dart';
import '../widgets/voice_text_field.dart';
import 'photo_annotate_screen.dart';

class CloseIssueSheet extends ConsumerStatefulWidget {
  final RedmineIssue issue;
  final RedmineMetadata metadata;
  final OutboxDraft? editingDraft;

  const CloseIssueSheet({
    super.key,
    required this.issue,
    required this.metadata,
    this.editingDraft,
  });

  @override
  ConsumerState<CloseIssueSheet> createState() => _CloseIssueSheetState();
}

class _CloseIssueSheetState extends ConsumerState<CloseIssueSheet> {
  final _notesCtrl = TextEditingController();
  final _picker = ImagePicker();
  final List<String> _photoPaths = [];

  int? _targetStatusId;
  int? _targetClosedCfId;
  bool _applyWatermark = false;
  bool _submitting = false;
  String _progressText = '';

  bool get _isEditingDraft => widget.editingDraft != null;

  @override
  void initState() {
    super.initState();
    _applyWatermark = ref.read(appSettingsProvider).watermarkEnabled;

    // Default to Completed (待验证), fallback to Closed
    final defaultStatus = findDefaultCloseStatus(widget.metadata.statuses);
    _targetStatusId = defaultStatus?.id ?? widget.issue.status.id;

    final scopedCfs = widget.metadata.customFieldsForProjectAndTracker(
      projectId: widget.issue.project.id,
      trackerId: widget.issue.tracker.id,
    );
    _targetClosedCfId = findClosedPictureField(scopedCfs)?.id;

    final draft = widget.editingDraft;
    if (draft != null) {
      _notesCtrl.text = (draft.payload['notes'] as String?) ?? '';
      final savedStatus = (draft.payload['status_id'] as num?)?.toInt();
      if (savedStatus != null &&
          widget.metadata.statuses.any((st) => st.id == savedStatus)) {
        _targetStatusId = savedStatus;
      }
      _photoPaths
        ..clear()
        ..addAll(draft.photoPaths);
      _targetClosedCfId = draft.targetPhotoCfId;
    }
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  String _findUnitValue() {
    for (final cf in widget.issue.customFields) {
      if (RegExp(r'unit|area|单元|区域', caseSensitive: false)
          .hasMatch(cf.name)) {
        return cf.value;
      }
    }
    return '';
  }

  String _findDisciplineValue() {
    for (final cf in widget.issue.customFields) {
      if (RegExp(r'discipline|专业', caseSensitive: false).hasMatch(cf.name)) {
        return cf.value;
      }
    }
    return '';
  }

  Future<void> _capturePhoto(ImageSource source) async {
    final s = AppStrings.of(context);
    try {
      if (source == ImageSource.gallery) {
        final list = await _picker.pickMultiImage();
        for (final xfile in list) {
          await _processAndAdd(xfile.path);
        }
      } else {
        final picked = await _picker.pickImage(source: ImageSource.camera);
        if (picked != null) {
          await _processAndAdd(picked.path);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${s.captureFailedPrefix}$e')),
        );
      }
    }
  }

  Future<void> _processAndAdd(String rawPath) async {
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
          projectName: widget.issue.project.name,
          unitName: _findUnitValue(),
          discipline: _findDisciplineValue(),
        ),
        settings: settings.copyWith(watermarkEnabled: true),
      );
    }

    if (mounted) {
      setState(() => _photoPaths.add(finalPath));
    }
  }

  Future<void> _annotatePhoto(int index) async {
    final updated = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PhotoAnnotateScreen(
          imagePath: _photoPaths[index],
          projectName: widget.issue.project.name,
          unitName: _findUnitValue(),
          discipline: _findDisciplineValue(),
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _photoPaths[index] = updated);
    }
  }

  Map<String, dynamic> _buildPayload() {
    return {
      if (_targetStatusId != null &&
          (_isEditingDraft || _targetStatusId != widget.issue.status.id))
        'status_id': _targetStatusId,
      if (_notesCtrl.text.trim().isNotEmpty) 'notes': _notesCtrl.text.trim(),
    };
  }

  Future<void> _saveToOutbox({String? errorNote}) async {
    final s = AppStrings.of(context);
    final server = ref.read(activeServerProvider);
    final existing = widget.editingDraft;
    final resolvedServerId = existing?.serverId ?? server?.id;
    if (resolvedServerId == null) return;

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
      type: OutboxDraftType.close,
      issueId: existing?.issueId ?? widget.issue.id,
      projectId: existing?.projectId ?? widget.issue.project.id,
      projectName: existing?.projectName.isNotEmpty == true
          ? existing!.projectName
          : widget.issue.project.name,
      summary: existing?.summary.isNotEmpty == true
          ? existing!.summary
          : s.closeDraftSummary(widget.issue.id, widget.issue.subject),
      payload: _buildPayload(),
      photoPaths: List<String>.from(_photoPaths),
      targetPhotoCfId: _targetClosedCfId,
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
            existing != null ? s.draftUpdatedSnack : s.closeDraftSavedSnack,
          ),
        ),
      );
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _submitClose() async {
    final s = AppStrings.of(context);

    final scopedCfs = widget.metadata.customFieldsForProjectAndTracker(
      projectId: widget.issue.project.id,
      trackerId: widget.issue.tracker.id,
    );
    if (_photoPaths.isEmpty && _targetClosedCfId != null) {
      final targetCf = scopedCfs.cast<RedmineCustomFieldDef?>().firstWhere(
            (cf) => cf?.id == _targetClosedCfId,
            orElse: () => null,
          );
      if (targetCf != null && targetCf.isRequired) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.pleaseAddPhotoForField(targetCf.name))),
        );
        return;
      }
    }

    if (_photoPaths.isEmpty && _notesCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.closeRequirePhotoOrNotesMsg)),
      );
      return;
    }
    final client = ref.read(apiClientProvider);
    if (client == null) return;

    setState(() {
      _submitting = true;
      _progressText = s.preparingSubmit;
    });

    try {
      final uploaded = <UploadedFileToken>[];
      for (var i = 0; i < _photoPaths.length; i++) {
        if (mounted) {
          setState(
            () => _progressText =
                s.uploadingClosedPhotoProgress(i + 1, _photoPaths.length),
          );
        }
        final path = _photoPaths[i];
        uploaded.add(await client.uploadFile(path, p.basename(path)));
      }

      if (mounted) setState(() => _progressText = s.updatingIssueProgress);
      await client.updateIssue(
        issueId: widget.issue.id,
        fields: _buildPayload(),
        uploadedPhotos: uploaded,
        closedCfId: _targetClosedCfId,
      );

      if (widget.editingDraft != null) {
        await ref
            .read(outboxProvider.notifier)
            .deleteDraft(widget.editingDraft!.id);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.closeSubmittedSnack(widget.issue.id))),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);

      final valErr = tryExtractRedmineValidationError(e);
      if (valErr != null) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(s.validationFailedDialogTitle),
            content: SingleChildScrollView(
              child: Text(s.validationFailedDialogBody(valErr.errors)),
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
          title: Text(s.closeFailedTitle),
          content: Text(s.closeFailedNetworkBody(friendlyErr)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.saveToOutboxShort),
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
    final scopedCfs = widget.metadata.customFieldsForProjectAndTracker(
      projectId: widget.issue.project.id,
      trackerId: widget.issue.tracker.id,
    );
    final attCfs = scopedCfs.where((cf) => cf.isAttachment).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditingDraft
              ? s.editCloseDraftTitle(widget.issue.id)
              : s.closeIssueTitle(widget.issue.id),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(
            color: const Color(0xFFF8FAFC),
            child: ListTile(
              title: Text(
                widget.issue.subject,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                s.currentStatusSubtitle(
                  widget.issue.project.name,
                  widget.issue.status.name,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.step1ClosedPhotoTitle,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            s.watermarkLabel,
                            style: const TextStyle(fontSize: 12),
                          ),
                          Switch(
                            value: _applyWatermark,
                            onChanged: (v) =>
                                setState(() => _applyWatermark = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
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
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: File(path).existsSync()
                                      ? Image.file(
                                          File(path),
                                          width: 104,
                                          height: 104,
                                          fit: BoxFit.cover,
                                        )
                                      : Container(
                                          width: 104,
                                          height: 104,
                                          color: Colors.grey.shade200,
                                          child: const Icon(Icons.broken_image),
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
                                        ? s.closedMainPhotoBadge
                                        : s.extraPhotoAnnotateBadge,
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
                      isExpanded: true,
                      initialValue: attCfs.any((c) => c.id == _targetClosedCfId)
                          ? _targetClosedCfId
                          : null,
                      decoration: InputDecoration(
                        labelText: s.bindFirstPhotoToClosedCfLabel,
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
                      onChanged: (v) => setState(() => _targetClosedCfId = v),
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
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: widget.metadata.statuses
                    .any((st) => st.id == _targetStatusId)
                ? _targetStatusId
                : null,
            decoration: InputDecoration(
              labelText: s.step2TargetStatusLabel,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            items: widget.metadata.statuses
                .map(
                  (st) => DropdownMenuItem<int>(
                    value: st.id,
                    child: Text(
                      st.id == widget.issue.status.id
                          ? s.keepCurrentStatusSuffix(st.name)
                          : st.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _targetStatusId = v),
          ),
          const SizedBox(height: 12),
          VoiceTextField(
            controller: _notesCtrl,
            label: s.step3CloseNotesLabel,
            hintText: s.closeNotesHint,
            maxLines: 4,
            minLines: 2,
          ),
          if (_submitting)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_progressText)),
                ],
              ),
            ),
          const SizedBox(height: 16),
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
                  onPressed: _submitting ? null : () => _saveToOutbox(),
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
                  onPressed: _submitting ? null : _submitClose,
                  icon: const Icon(Icons.check_circle, size: 18),
                  label: Text(
                    s.submitCloseButton,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
