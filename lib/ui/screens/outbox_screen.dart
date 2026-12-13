import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/redmine_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../utils/redmine_validation_helper.dart';
import 'close_issue_sheet.dart';
import 'create_issue_screen.dart';

class OutboxScreen extends ConsumerStatefulWidget {
  const OutboxScreen({super.key});

  @override
  ConsumerState<OutboxScreen> createState() => _OutboxScreenState();
}

class _OutboxScreenState extends ConsumerState<OutboxScreen> {
  bool _syncing = false;
  String _statusMsg = '';

  Future<void> _syncAll() async {
    final s = AppStrings.of(context);
    if (_syncing) return;
    setState(() {
      _syncing = true;
      _statusMsg = s.startingBatchSync;
    });

    try {
      final summary = await ref.read(outboxProvider.notifier).syncAll(
            onProgress: (p) {
              if (mounted) setState(() => _statusMsg = p.message);
            },
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.syncSummarySnack(summary.succeeded, summary.failed),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _syncing = false;
          _statusMsg = '';
        });
      }
    }
  }

  Future<void> _editDraft(OutboxDraft draft) async {
    final s = AppStrings.of(context);
    final activeServer = ref.read(activeServerProvider);
    RedmineMetadata? meta;
    if (activeServer != null &&
        activeServer.id == draft.serverId &&
        ref.exists(metadataProvider)) {
      meta = ref.read(metadataProvider).valueOrNull;
    }
    meta ??= await ref.read(appDatabaseProvider).loadMetadataCache(draft.serverId);

    if (!mounted) return;
    if (draft.type == OutboxDraftType.create) {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => CreateIssueScreen(
            metadata: meta,
            initialProjectId: draft.projectId > 0 ? draft.projectId : null,
            editingDraft: draft,
          ),
        ),
      );
      return;
    }

    if (meta == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.metadataUnavailableForEdit)),
      );
      return;
    }

    final issueId = draft.issueId ?? 0;
    final cleanSubject = draft.summary.replaceFirst(
      RegExp(r'^(?:闭环|閉環|Close)\s*#\d+\s*[:：]\s*', caseSensitive: false),
      '',
    );
    final projectTrackers = meta.trackersForProject(draft.projectId);
    final tracker = projectTrackers.isNotEmpty
        ? RedmineIdName(
            id: projectTrackers.first.id,
            name: projectTrackers.first.name,
          )
        : (meta.trackers.isNotEmpty
            ? RedmineIdName(
                id: meta.trackers.first.id,
                name: meta.trackers.first.name,
              )
            : const RedmineIdName(id: 0, name: ''));

    final placeholderIssue = RedmineIssue(
      id: issueId,
      subject: cleanSubject.isNotEmpty ? cleanSubject : draft.summary,
      project: RedmineIdName(id: draft.projectId, name: draft.projectName),
      tracker: tracker,
      status: const RedmineStatus(id: 0, name: '-'),
      priority: const RedmineIdName(id: 0, name: ''),
      author: const RedmineIdName(id: 0, name: ''),
    );

    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CloseIssueSheet(
          issue: placeholderIssue,
          metadata: meta!,
          editingDraft: draft,
        ),
      ),
    );
  }

  String _formatStoredError(String raw, AppStrings s) {
    if (raw.contains('status code of 422') ||
        raw.contains('DioException [bad response]')) {
      return s.legacyValidation422Summary;
    }
    return raw;
  }

  Future<void> _syncOne(OutboxDraft draft) async {
    final s = AppStrings.of(context);
    final servers = ref.read(serversProvider).valueOrNull ?? const [];
    final server = servers.cast<ServerConnection?>().firstWhere(
          (sv) => sv?.id == draft.serverId,
          orElse: () => null,
        );
    if (server == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.serverNotFoundForDraft)),
      );
      return;
    }

    setState(() => _syncing = true);
    try {
      await ref.read(outboxProvider.notifier).syncOne(draft, server);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.syncedSingleSnack(draft.summary))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(s.syncFailedSnack(formatRedmineErrorMessage(e, s))),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final drafts = ref.watch(outboxProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.outboxTitle(drafts.length)),
        actions: [
          if (drafts.isNotEmpty)
            TextButton.icon(
              onPressed: _syncing ? null : _syncAll,
              icon: const Icon(Icons.sync),
              label: Text(s.syncAllButton),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_syncing) ...[
            const LinearProgressIndicator(),
            if (_statusMsg.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_statusMsg),
              ),
          ],
          Expanded(
            child: drafts.isEmpty
                ? Center(
                    child: Text(
                      s.emptyOutboxMsg,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xFF64748B)),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: drafts.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final d = drafts[idx];
                      final isClose = d.type == OutboxDraftType.close;
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Chip(
                                    label: Text(
                                      isClose
                                          ? s.draftTypeClose
                                          : s.draftTypeCreate,
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    backgroundColor: isClose
                                        ? const Color(0xFFDCFCE7)
                                        : const Color(0xFFDBEAFE),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      d.projectName,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF475569),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    s.draftPhotoCount(d.photoPaths.length),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                d.summary,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14.5,
                                ),
                              ),
                              if (d.photoPaths.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                SizedBox(
                                  height: 64,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: d.photoPaths.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 6),
                                    itemBuilder: (_, pIdx) {
                                      final file = File(d.photoPaths[pIdx]);
                                      return ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: file.existsSync()
                                            ? Image.file(
                                                file,
                                                width: 64,
                                                height: 64,
                                                fit: BoxFit.cover,
                                              )
                                            : Container(
                                                width: 64,
                                                height: 64,
                                                color: Colors.grey.shade200,
                                                child: const Icon(
                                                  Icons.broken_image,
                                                ),
                                              ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                              if (d.errorMessage != null &&
                                  d.errorMessage!.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  s.lastFailureReason(
                                    _formatStoredError(d.errorMessage!, s),
                                  ),
                                  style: const TextStyle(
                                    color: Color(0xFFB91C1C),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Align(
                                alignment: Alignment.centerRight,
                                child: Wrap(
                                  alignment: WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: [
                                    TextButton.icon(
                                      onPressed: _syncing
                                          ? null
                                          : () => ref
                                              .read(outboxProvider.notifier)
                                              .deleteDraft(d.id),
                                      icon: const Icon(Icons.delete_outline),
                                      label: Text(s.delete),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: _syncing
                                          ? null
                                          : () => _editDraft(d),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                      ),
                                      label: Text(s.editDraftButton),
                                    ),
                                    FilledButton.icon(
                                      onPressed:
                                          _syncing ? null : () => _syncOne(d),
                                      icon: const Icon(
                                        Icons.cloud_upload_outlined,
                                      ),
                                      label: Text(s.syncNowButton),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
