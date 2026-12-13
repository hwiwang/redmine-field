import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/api/redmine_api_client.dart';
import '../../data/models/redmine_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../utils/journal_formatter.dart';
import '../../utils/redmine_validation_helper.dart';
import '../widgets/authenticated_image.dart';
import 'close_issue_sheet.dart';
import 'edit_issue_screen.dart';

class IssueDetailScreen extends ConsumerStatefulWidget {
  final RedmineIssue initialIssue;
  final RedmineMetadata metadata;

  const IssueDetailScreen({
    super.key,
    required this.initialIssue,
    required this.metadata,
  });

  @override
  ConsumerState<IssueDetailScreen> createState() => _IssueDetailScreenState();
}

class _IssueDetailScreenState extends ConsumerState<IssueDetailScreen> {
  late RedmineIssue _issue;
  final Map<int, RedmineAttachment> _resolvedCfAttachments = {};
  final Map<int, String> _userNamesById = {};
  int _journalFilterTab = 0;
  bool _loading = true;
  bool _deleting = false;
  bool _changed = false;
  IssuePermissions? _permissions;

  @override
  void initState() {
    super.initState();
    _issue = widget.initialIssue;
    if (widget.metadata.user?.admin == true) {
      _permissions = IssuePermissions(
        canEdit: true,
        canDelete: true,
        canAddNotes: true,
        isAuthoritative: true,
        allowedStatuses: _issue.allowedStatuses,
      );
    }
    _seedKnownUsers(_issue);
    _refreshDetail();
  }

  void _seedKnownUsers(RedmineIssue issue) {
    final currentUser = widget.metadata.user;
    if (currentUser != null && currentUser.id > 0) {
      _userNamesById[currentUser.id] = currentUser.displayName;
    }
    if (issue.author.id > 0 && issue.author.name.isNotEmpty) {
      _userNamesById[issue.author.id] = issue.author.name;
    }
    final assignee = issue.assignedTo;
    if (assignee != null && assignee.id > 0 && assignee.name.isNotEmpty) {
      _userNamesById[assignee.id] = assignee.name;
    }
  }

  Future<void> _refreshDetail() async {
    final client = ref.read(apiClientProvider);
    if (client == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _permissions ??= IssuePermissions(
            canEdit: true,
            canDelete: widget.metadata.user?.admin == true,
            canAddNotes: true,
            isAuthoritative: false,
            allowedStatuses: _issue.allowedStatuses,
          );
        });
      }
      return;
    }

    final permsFuture = client
        .fetchIssuePermissions(
          _issue,
          currentUser: widget.metadata.user,
        )
        .then<IssuePermissions?>((value) => value)
        .catchError((_) => null);

    try {
      final full = await client.fetchIssueDetail(_issue.id);
      final perms = await permsFuture;
      if (mounted) {
        setState(() {
          _issue = full;
          _seedKnownUsers(full);
          if (perms != null) {
            _permissions = IssuePermissions(
              canEdit: perms.canEdit,
              canDelete: perms.canDelete,
              canAddNotes: perms.canAddNotes,
              isAuthoritative: perms.isAuthoritative,
              allowedStatuses: perms.allowedStatuses.isNotEmpty
                  ? perms.allowedStatuses
                  : full.allowedStatuses,
              editFormSchema: perms.editFormSchema,
            );
          }
          _loading = false;
        });
      }
      await Future.wait([
        _resolveCustomFieldAttachments(client, full),
        _resolveJournalUsers(client, full),
      ]);
    } catch (_) {
      final perms = await permsFuture;
      if (mounted) {
        setState(() {
          if (perms != null) {
            _permissions = perms;
          }
          _loading = false;
        });
      }
      await Future.wait([
        _resolveCustomFieldAttachments(client, _issue),
        _resolveJournalUsers(client, _issue),
      ]);
    }
  }

  Future<void> _openEditIssue() async {
    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => EditIssueScreen(
          issue: _issue,
          metadata: widget.metadata,
          permissions: _permissions,
        ),
      ),
    );
    if (updated == true) {
      _changed = true;
      await _refreshDetail();
    }
  }

  Future<void> _confirmAndDeleteIssue() async {
    final s = AppStrings.of(context);
    final client = ref.read(apiClientProvider);
    if (client == null || _deleting) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.deleteIssueConfirmTitle),
        content: Text(s.deleteIssueConfirmBody(_issue.id, _issue.subject)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.confirmDeleteBtn),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await client.deleteIssue(_issue.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.issueDeletedMsg(_issue.id))),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      if (isRedmineNotFoundError(e)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.issueDeletedMsg(_issue.id))),
        );
        Navigator.of(context).pop(true);
        return;
      }
      if (isRedmineForbiddenError(e)) {
        final cur = _permissions;
        setState(() {
          _deleting = false;
          if (cur != null) {
            _permissions = IssuePermissions(
              canEdit: cur.canEdit,
              canDelete: false,
              canAddNotes: cur.canAddNotes,
              isAuthoritative: cur.isAuthoritative,
              allowedStatuses: cur.allowedStatuses,
              editFormSchema: cur.editFormSchema,
            );
          }
        });
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(s.deletePermissionDeniedTitle),
            content: Text(s.deletePermissionDeniedBody),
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

      setState(() => _deleting = false);
      final friendlyErr = formatRedmineErrorMessage(e, s);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(s.deleteFailedTitle),
          content: Text(friendlyErr),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(s.confirm),
            ),
          ],
        ),
      );
    }
  }

  Future<void> _resolveJournalUsers(
    RedmineApiClient client,
    RedmineIssue issue,
  ) async {
    final discovered = <int, String>{};
    if (issue.project.id > 0) {
      try {
        final members = await client.fetchProjectAssignees(issue.project.id);
        for (final m in members) {
          if (m.id > 0 && m.name.isNotEmpty) {
            discovered[m.id] = m.name;
          }
        }
      } catch (_) {}
    }

    final missingUserIds = <int>{};
    for (final j in issue.journals) {
      for (final d in j.details) {
        if (d.property == 'attr' && d.name == 'assigned_to_id') {
          for (final raw in [d.oldValue, d.newValue]) {
            final uid = int.tryParse((raw ?? '').trim());
            if (uid != null &&
                uid > 0 &&
                !_userNamesById.containsKey(uid) &&
                !discovered.containsKey(uid)) {
              missingUserIds.add(uid);
            }
          }
        }
      }
    }

    for (final uid in missingUserIds.take(10)) {
      final name = await client.fetchUserName(uid);
      if (name != null && name.isNotEmpty) {
        discovered[uid] = name;
      }
    }

    if (mounted && discovered.isNotEmpty) {
      setState(() => _userNamesById.addAll(discovered));
    }
  }

  Future<void> _resolveCustomFieldAttachments(
    RedmineApiClient client,
    RedmineIssue issue,
  ) async {
    final scopedCfs = widget.metadata.customFieldsForProjectAndTracker(
      projectId: issue.project.id,
      trackerId: issue.tracker.id,
    );
    final idsToFetch = <int>{};
    for (final cf in scopedCfs.where((c) => c.isAttachment)) {
      final attId = issue.attachmentIdForCustomField(cf.id);
      if (attId != null &&
          !issue.attachments.any((a) => a.id == attId) &&
          !_resolvedCfAttachments.containsKey(attId)) {
        idsToFetch.add(attId);
      }
    }

    final attCfIds = widget.metadata.customFields
        .where((c) => c.isAttachment)
        .map((c) => c.id)
        .toSet();
    for (final j in issue.journals) {
      for (final d in j.details) {
        int? candidateId;
        if (d.property == 'cf') {
          final cfId = int.tryParse(d.name.trim());
          if (cfId != null && attCfIds.contains(cfId)) {
            candidateId = int.tryParse((d.newValue ?? '').trim());
          }
        } else if (d.property == 'attachment' &&
            (d.newValue ?? '').trim().isNotEmpty) {
          candidateId = int.tryParse(d.name.trim());
        }
        if (candidateId != null &&
            candidateId > 0 &&
            !issue.attachments.any((a) => a.id == candidateId) &&
            !_resolvedCfAttachments.containsKey(candidateId)) {
          idsToFetch.add(candidateId);
        }
      }
    }
    if (idsToFetch.isEmpty) return;

    final fetched = <int, RedmineAttachment>{};
    for (final attId in idsToFetch) {
      RedmineAttachment? att;
      try {
        att = await client.fetchAttachment(attId);
      } catch (_) {}
      fetched[attId] = att ??
          RedmineAttachment(
            id: attId,
            filename: 'photo_$attId.jpg',
            contentType: 'image/jpeg',
            contentUrl: '/attachments/download/$attId',
          );
    }
    if (mounted && fetched.isNotEmpty) {
      setState(() => _resolvedCfAttachments.addAll(fetched));
    }
  }

  RedmineAttachment? _findAttachment(int? id) {
    if (id == null) return null;
    final fromIssue = _issue.attachments.cast<RedmineAttachment?>().firstWhere(
          (a) => a?.id == id,
          orElse: () => null,
        );
    return fromIssue ?? _resolvedCfAttachments[id];
  }

  List<RedmineAttachment> _resolveClosedAttachments(
    RedmineCustomFieldDef? closedCf,
    RedmineCustomFieldDef? asFoundCf,
  ) {
    final cfAttId =
        closedCf != null ? _issue.attachmentIdForCustomField(closedCf.id) : null;
    final direct = _findAttachment(cfAttId);
    if (direct != null) return [direct];

    for (final j in _issue.journals.reversed) {
      final refs = extractInlineImageRefs(j.notes);
      final matched = matchAttachmentsByRefs(refs, _issue.attachments);
      if (matched.isNotEmpty) return matched;
    }

    if (_issue.isCompletedOrClosed) {
      final usedIds = <int>{};
      if (asFoundCf != null) {
        final afId = _issue.attachmentIdForCustomField(asFoundCf.id);
        if (afId != null) usedIds.add(afId);
      }
      final unused = _issue.attachments
          .where((a) => a.isImage && !usedIds.contains(a.id))
          .toList();
      if (unused.isNotEmpty) return [unused.last];
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final client = ref.watch(apiClientProvider);
    final scopedCfs = widget.metadata.customFieldsForProjectAndTracker(
      projectId: _issue.project.id,
      trackerId: _issue.tracker.id,
    );
    final asFoundCf = findAsFoundPictureField(scopedCfs);
    final closedCf = findClosedPictureField(scopedCfs);

    final asFoundCfAtt = asFoundCf != null
        ? _findAttachment(_issue.attachmentIdForCustomField(asFoundCf.id))
        : null;
    final closedAtts = _resolveClosedAttachments(closedCf, asFoundCf);
    final shownIds = <int>{
      if (asFoundCfAtt != null) asFoundCfAtt.id,
      for (final c in closedAtts) c.id,
    };
    final regularImages = _issue.attachments.where((a) => a.isImage).toList();
    final asFoundAtt = asFoundCfAtt ??
        (asFoundCf == null
            ? regularImages.cast<RedmineAttachment?>().firstWhere(
                  (a) => a != null && !shownIds.contains(a.id),
                  orElse: () => null,
                )
            : null);
    if (asFoundAtt != null) shownIds.add(asFoundAtt.id);
    final otherImages =
        regularImages.where((a) => !shownIds.contains(a.id)).toList();
    final attCfIds = widget.metadata.customFields
        .where((c) => c.isAttachment)
        .map((c) => c.id)
        .toSet();
    final textCfs =
        _issue.customFields.where((c) => !attCfIds.contains(c.id)).toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_deleting) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.issueDetailTitle(_issue.id)),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _deleting ? null : () => Navigator.of(context).pop(_changed),
          ),
          actions: [
            if (_permissions?.canEdit == true)
              IconButton(
                key: const ValueKey('issue_detail_edit_btn'),
                tooltip: s.editIssueAction,
                icon: const Icon(Icons.edit_outlined),
                onPressed: _deleting ? null : _openEditIssue,
              ),
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _deleting ? null : _refreshDetail,
            ),
            if (_permissions?.canDelete == true)
              PopupMenuButton<String>(
                key: const ValueKey('issue_detail_more_btn'),
                tooltip: s.moreActionsTooltip,
                enabled: !_deleting,
                onSelected: (value) {
                  if (value == 'delete') {
                    _confirmAndDeleteIssue();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem<String>(
                    value: 'delete',
                    child: Row(
                      children: [
                        const Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          s.deleteIssueAction,
                          style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _refreshDetail,
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              if (_loading || _deleting) const LinearProgressIndicator(),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _ChipTag(_issue.project.name, const Color(0xFF1B365D)),
                          _ChipTag(_issue.tracker.name, const Color(0xFF334155)),
                          _ChipTag(
                            _issue.status.name,
                            _issue.isCompletedOrClosed
                                ? const Color(0xFF15803D)
                                : const Color(0xFFD97706),
                          ),
                          _ChipTag(_issue.priority.name, const Color(0xFF2563EB)),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _issue.subject,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (stripHtmlToText(_issue.description).isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          s.descSectionTitle,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(stripHtmlToText(_issue.description)),
                      ],
                    ],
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
                      Text(
                        s.attributesSectionTitle,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const Divider(),
                      _MetaRow(s.attrAuthor, _issue.author.name),
                      _MetaRow(s.attrAssignee, _issue.assignedTo?.name ?? '-'),
                      _MetaRow(s.attrStartDate, _issue.startDate),
                      _MetaRow(s.attrDueDate, _issue.dueDate),
                      for (final cf in textCfs)
                        if (cf.value.isNotEmpty) _MetaRow(cf.name, cf.value),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              if (client != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.photoCompareTitle,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _PhotoCompareSlot(
                                title: asFoundCf?.name ?? s.asFoundFallbackTitle,
                                emptyText: s.noPhotoPlaceholder,
                                client: client,
                                attachment: asFoundAtt,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _PhotoCompareSlot(
                                title: closedCf?.name ?? s.closedFallbackTitle,
                                emptyText: s.noPhotoPlaceholder,
                                client: client,
                                attachment:
                                    closedAtts.isNotEmpty ? closedAtts.first : null,
                              ),
                            ),
                          ],
                        ),
                        if (otherImages.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            s.otherAttachmentsTitle(otherImages.length),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 100,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: otherImages.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (_, idx) {
                                final att = otherImages[idx];
                                return ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: AuthenticatedImage(
                                    apiClient: client,
                                    imageUrl: att.contentUrl,
                                    title: att.filename,
                                    width: 110,
                                    height: 100,
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (_issue.journals.isNotEmpty) ...[
                const SizedBox(height: 10),
                _buildJournalsCard(client, s),
              ],
              const SizedBox(height: 80),
            ],
          ),
        ),
        bottomNavigationBar: _permissions?.canEdit == true
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                  child: FilledButton.icon(
                    onPressed: _deleting
                        ? null
                        : () async {
                            final updated =
                                await Navigator.of(context).push<bool>(
                              MaterialPageRoute(
                                builder: (_) => CloseIssueSheet(
                                  issue: _issue,
                                  metadata: widget.metadata,
                                ),
                              ),
                            );
                            if (updated == true) {
                              _changed = true;
                              await _refreshDetail();
                            }
                          },
                    icon: const Icon(Icons.camera_alt),
                    label: Text(s.closeIssueBottomButton),
                  ),
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildJournalsCard(RedmineApiClient? client, AppStrings s) {
    final entries = _issue.journals.asMap().entries.where((entry) {
      final j = entry.value;
      final hasNotes = stripHtmlToText(j.notes).isNotEmpty;
      final hasInlineImgs = extractInlineImageRefs(j.notes).isNotEmpty;
      final hasDetails = j.details.isNotEmpty;
      if (_journalFilterTab == 1) return hasNotes || hasInlineImgs;
      if (_journalFilterTab == 2) return hasDetails;
      return hasNotes || hasInlineImgs || hasDetails;
    }).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.journalsSectionTitle,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  s.journalCount(_issue.journals.length),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final item in [
                  (0, s.journalTabAll),
                  (1, s.journalTabNotes),
                  (2, s.journalTabChanges),
                ])
                  ChoiceChip(
                    label: Text(item.$2, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    selected: _journalFilterTab == item.$1,
                    onSelected: (_) =>
                        setState(() => _journalFilterTab = item.$1),
                  ),
              ],
            ),
            const Divider(),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: Text(
                    s.noJournalsInFilter,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                ),
              )
            else
              for (var i = 0; i < entries.length; i++) ...[
                _buildJournalEntry(
                  entries[i].key + 1,
                  entries[i].value,
                  client,
                  s,
                ),
                if (i < entries.length - 1) const Divider(height: 16),
              ],
          ],
        ),
      ),
    );
  }

  Widget _buildJournalEntry(
    int seqNumber,
    RedmineJournal journal,
    RedmineApiClient? client,
    AppStrings s,
  ) {
    final showDetails = _journalFilterTab != 1 && journal.details.isNotEmpty;
    final formattedDetails = showDetails
        ? journal.details
            .map(
              (d) => formatJournalDetail(
                d,
                metadata: widget.metadata,
                userNamesById: _userNamesById,
                strings: s,
              ),
            )
            .toList()
        : const <FormattedJournalDetail>[];

    final noteText = stripHtmlToText(journal.notes);
    final showNotes = _journalFilterTab != 2 && noteText.isNotEmpty;

    final journalImages = <RedmineAttachment>[];
    final seenAttIds = <int>{};
    if (showDetails) {
      for (final fd in formattedDetails) {
        final att = _findAttachment(fd.attachmentId);
        if (att != null && att.isImage && seenAttIds.add(att.id)) {
          journalImages.add(att);
        }
      }
    }
    if (_journalFilterTab != 2) {
      final inlineRefs = extractInlineImageRefs(journal.notes);
      for (final att in matchAttachmentsByRefs(inlineRefs, _issue.attachments)) {
        if (att.isImage && seenAttIds.add(att.id)) {
          journalImages.add(att);
        }
      }
    }

    final localTime = formatLocalJournalTime(journal.createdOn);
    final author = journal.user.trim().isEmpty ? 'System' : journal.user.trim();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
              children: [
                TextSpan(
                  text: '#$seqNumber · ',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
                TextSpan(text: s.journalUpdatedByPrefix),
                TextSpan(
                  text: author,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E293B),
                  ),
                ),
                TextSpan(text: s.journalUpdatedAtMid),
                TextSpan(text: localTime),
              ],
            ),
          ),
          if (formattedDetails.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final fd in formattedDetails)
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '• ',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    Expanded(child: _buildFormattedDetailRichText(fd, s)),
                  ],
                ),
              ),
          ],
          if (journalImages.isNotEmpty && client != null) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: journalImages.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final att = journalImages[idx];
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: AuthenticatedImage(
                      apiClient: client,
                      imageUrl: att.contentUrl,
                      title: att.filename,
                      width: 84,
                      height: 84,
                    ),
                  );
                },
              ),
            ),
          ],
          if (showNotes) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Text(
                noteText,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF1E293B),
                  height: 1.4,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFormattedDetailRichText(
    FormattedJournalDetail fd,
    AppStrings s,
  ) {
    const baseStyle = TextStyle(fontSize: 12.5, color: Color(0xFF475569));
    const boldLabelStyle = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: Color(0xFF1E293B),
    );
    const valueStyle = TextStyle(
      fontSize: 12.5,
      fontStyle: FontStyle.italic,
      color: Color(0xFF0F172A),
    );

    if (fd.oldDisplay != null &&
        fd.oldDisplay!.isNotEmpty &&
        fd.newDisplay != null &&
        fd.newDisplay!.isNotEmpty) {
      return Text.rich(
        TextSpan(
          style: baseStyle,
          children: [
            TextSpan(text: fd.fieldLabel, style: boldLabelStyle),
            TextSpan(text: s.journalChangedFromMid),
            TextSpan(text: fd.oldDisplay, style: valueStyle),
            TextSpan(text: s.journalChangedToMid),
            TextSpan(text: fd.newDisplay, style: valueStyle),
          ],
        ),
      );
    }

    if ((fd.oldDisplay == null || fd.oldDisplay!.isEmpty) &&
        fd.newDisplay != null &&
        fd.newDisplay!.isNotEmpty) {
      if (fd.isFileAdded) {
        return Text.rich(
          TextSpan(
            style: baseStyle,
            children: [
              TextSpan(text: '${fd.fieldLabel} ', style: boldLabelStyle),
              TextSpan(
                text: fd.newDisplay,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextSpan(text: ' ${fd.actionVerb}'),
            ],
          ),
        );
      }
      return Text.rich(
        TextSpan(
          style: baseStyle,
          children: [
            TextSpan(text: fd.fieldLabel, style: boldLabelStyle),
            TextSpan(text: ' ${fd.actionVerb} '),
            TextSpan(text: fd.newDisplay, style: valueStyle),
          ],
        ),
      );
    }

    return Text.rich(
      TextSpan(
        style: baseStyle,
        children: [
          TextSpan(text: fd.fieldLabel, style: boldLabelStyle),
          TextSpan(text: ' ${fd.description}'),
        ],
      ),
    );
  }
}

class _ChipTag extends StatelessWidget {
  final String text;
  final Color color;
  const _ChipTag(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withAlpha(80)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;
  const _MetaRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            child: Text(
              value.trim().isEmpty ? '-' : value,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoCompareSlot extends StatelessWidget {
  final String title;
  final String emptyText;
  final RedmineApiClient client;
  final RedmineAttachment? attachment;

  const _PhotoCompareSlot({
    required this.title,
    required this.emptyText,
    required this.client,
    required this.attachment,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: attachment == null
              ? Container(
                  height: 140,
                  width: double.infinity,
                  color: const Color(0xFFF1F5F9),
                  alignment: Alignment.center,
                  child: Text(
                    emptyText,
                    style: const TextStyle(color: Color(0xFF94A3B8)),
                  ),
                )
              : AuthenticatedImage(
                  apiClient: client,
                  imageUrl: attachment!.contentUrl,
                  title: title,
                  height: 140,
                  width: double.infinity,
                ),
        ),
      ],
    );
  }
}
