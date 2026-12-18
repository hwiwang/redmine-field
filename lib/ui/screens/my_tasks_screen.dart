import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/redmine_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../utils/journal_formatter.dart';
import '../../utils/redmine_validation_helper.dart';
import 'close_issue_sheet.dart';
import 'issue_detail_screen.dart';

enum _MyTaskCategory { assigned, reported }

enum _MyTaskStatusScope { open, closed, total }

enum _MyTaskDatePreset { all, last7Days, last30Days, thisMonth, custom }

class MyTasksScreen extends ConsumerStatefulWidget {
  final RedmineMetadata? metadata;
  final VoidCallback? onMutated;
  final DateTime Function()? nowProvider;

  const MyTasksScreen({
    super.key,
    this.metadata,
    this.onMutated,
    this.nowProvider,
  });

  @override
  ConsumerState<MyTasksScreen> createState() => _MyTasksScreenState();
}

class _MyTasksScreenState extends ConsumerState<MyTasksScreen> {
  int? _selectedProjectId; // null => All projects (matching Redmine Web)
  _MyTaskCategory _category = _MyTaskCategory.assigned;
  _MyTaskStatusScope _statusScope = _MyTaskStatusScope.open;
  IssueSortField _sortField = IssueSortField.updatedOn;
  bool _sortDescending = true;
  IssueDateFilterField _dateFilterField = IssueDateFilterField.updatedOn;
  _MyTaskDatePreset _datePreset = _MyTaskDatePreset.all;
  DateTimeRange? _customDateRange;

  MyIssuesSummary _summary = const MyIssuesSummary();
  int? _resolvedUserId;
  bool _loadingSummary = false;

  List<RedmineIssue> _issues = const [];
  int _totalCount = 0;
  int _nextServerOffset = 0;
  bool _hasMore = false;
  bool _loadingIssues = false;
  bool _offlineBanner = false;
  String? _errorMsg;
  int _loadEpoch = 0;

  @override
  void initState() {
    super.initState();
    _resolvedUserId = widget.metadata?.user?.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reloadAll();
    });
  }

  RedmineMetadata? _effectiveMetadata() {
    if (widget.metadata != null) return widget.metadata;
    if (ref.exists(metadataProvider)) {
      return ref.read(metadataProvider).valueOrNull;
    }
    return null;
  }

  String _statusParamForScope(_MyTaskStatusScope scope) {
    switch (scope) {
      case _MyTaskStatusScope.open:
        return 'open';
      case _MyTaskStatusScope.closed:
        return 'closed';
      case _MyTaskStatusScope.total:
        return '*';
    }
  }

  DateTime _currentLocalTime() =>
      (widget.nowProvider?.call() ?? DateTime.now()).toLocal();

  ({String? from, String? to}) _resolveActiveDateRange() {
    if (_datePreset == _MyTaskDatePreset.all) {
      return (from: null, to: null);
    }
    final fmt = DateFormat('yyyy-MM-dd');
    final now = _currentLocalTime();
    final today = DateTime(now.year, now.month, now.day);
    switch (_datePreset) {
      case _MyTaskDatePreset.all:
        return (from: null, to: null);
      case _MyTaskDatePreset.last7Days:
        final start = today.subtract(const Duration(days: 6));
        return (from: fmt.format(start), to: fmt.format(today));
      case _MyTaskDatePreset.last30Days:
        final start = today.subtract(const Duration(days: 29));
        return (from: fmt.format(start), to: fmt.format(today));
      case _MyTaskDatePreset.thisMonth:
        final start = DateTime(today.year, today.month, 1);
        final end = DateTime(today.year, today.month + 1, 0);
        return (from: fmt.format(start), to: fmt.format(end));
      case _MyTaskDatePreset.custom:
        final range = _customDateRange;
        if (range == null) return (from: null, to: null);
        return (from: fmt.format(range.start), to: fmt.format(range.end));
    }
  }

  bool get _hasDateRangeFilter => _resolveActiveDateRange().from != null;

  IssueFilter _buildCurrentFilter() {
    final uid = _resolvedUserId ?? _effectiveMetadata()?.user?.id;
    final userParam = (uid != null && uid > 0) ? '$uid' : 'me';
    final range = _resolveActiveDateRange();
    final hasDate = range.from != null || range.to != null;
    return IssueFilter(
      projectId: _selectedProjectId,
      statusId: _statusParamForScope(_statusScope),
      assignedToId: _category == _MyTaskCategory.assigned ? userParam : null,
      authorId: _category == _MyTaskCategory.reported ? userParam : null,
      sortField: _sortField,
      sortDescending: _sortDescending,
      dateFilterField: hasDate ? _dateFilterField : null,
      dateFrom: hasDate ? range.from : null,
      dateTo: hasDate ? range.to : null,
    );
  }

  Future<void> _reloadAll() async {
    final epoch = ++_loadEpoch;
    await _loadSummary(epoch: epoch);
    if (!mounted || epoch != _loadEpoch) return;
    await _loadIssues(reset: true, epoch: epoch);
  }

  Future<void> _loadSummary({int? epoch}) async {
    final client = ref.read(apiClientProvider);
    if (client == null) return;
    final currentEpoch = epoch ?? _loadEpoch;
    final range = _resolveActiveDateRange();
    final hasDate = range.from != null || range.to != null;

    if (mounted) setState(() => _loadingSummary = true);
    try {
      final uid = _resolvedUserId ?? _effectiveMetadata()?.user?.id;
      final summary = await client.fetchMyIssuesSummary(
        projectId: _selectedProjectId,
        currentUserId: uid,
        dateFilterField: hasDate ? _dateFilterField : null,
        dateFrom: hasDate ? range.from : null,
        dateTo: hasDate ? range.to : null,
      );
      if (!mounted || currentEpoch != _loadEpoch) return;
      setState(() {
        _summary = summary;
        if (summary.resolvedUserId != null && summary.resolvedUserId! > 0) {
          _resolvedUserId = summary.resolvedUserId;
        }
        _loadingSummary = false;
      });
    } catch (_) {
      if (mounted && currentEpoch == _loadEpoch) {
        setState(() => _loadingSummary = false);
      }
    }
  }

  Future<void> _loadIssues({bool reset = true, int? epoch}) async {
    final server = ref.read(activeServerProvider);
    final client = ref.read(apiClientProvider);
    if (client == null) return;
    final currentEpoch = epoch ?? ++_loadEpoch;

    setState(() {
      _loadingIssues = true;
      _errorMsg = null;
      _offlineBanner = false;
    });

    final filter = _buildCurrentFilter();
    final offset = reset ? 0 : _nextServerOffset;
    final isDefaultSort =
        _sortField == IssueSortField.updatedOn && _sortDescending;
    final canUseOfflineCache = isDefaultSort && !filter.hasDateRangeFilter;
    final cacheKey =
        'mytasks::${server?.id ?? "none"}::${_selectedProjectId ?? "all"}::${_category.name}::${_statusScope.name}';

    try {
      final page = await client.fetchIssues(filter, offset: offset, limit: 25);
      if (!mounted || currentEpoch != _loadEpoch) return;
      final List<RedmineIssue> rawMerged;
      if (reset) {
        rawMerged = page.issues;
      } else {
        final existingIds = _issues.map((i) => i.id).toSet();
        rawMerged = [
          ..._issues,
          for (final item in page.issues)
            if (existingIds.add(item.id)) item,
        ];
      }
      final merged = !page.hasMore
          ? sortIssuesLocally(
              rawMerged,
              sortField: _sortField,
              sortDescending: _sortDescending,
              priorities: _effectiveMetadata()?.priorities ?? const [],
            )
          : rawMerged;
      if (reset && server != null && canUseOfflineCache) {
        await ref
            .read(appDatabaseProvider)
            .saveIssuesCache(cacheKey, server.id, merged);
      }
      if (!mounted || currentEpoch != _loadEpoch) return;
      setState(() {
        _issues = merged;
        _totalCount = page.totalCount;
        _nextServerOffset = page.nextServerOffset;
        _hasMore = page.hasMore;
        _loadingIssues = false;
      });
    } catch (e) {
      final cached = (server != null && canUseOfflineCache)
          ? await ref.read(appDatabaseProvider).loadIssuesCache(cacheKey)
          : const <RedmineIssue>[];
      if (!mounted || currentEpoch != _loadEpoch) return;
      final s = AppStrings.of(context);
      setState(() {
        _loadingIssues = false;
        if (cached.isNotEmpty && reset) {
          _issues = cached;
          _totalCount = cached.length;
          _nextServerOffset = cached.length;
          _hasMore = false;
          _offlineBanner = true;
        } else {
          _errorMsg = formatRedmineErrorMessage(e, s);
        }
      });
    }
  }

  void _selectCell(_MyTaskCategory category, _MyTaskStatusScope scope) {
    if (_category == category && _statusScope == scope && !_loadingIssues) {
      return;
    }
    setState(() {
      _category = category;
      _statusScope = scope;
    });
    _loadIssues(reset: true);
  }

  Future<void> _openDetail(RedmineIssue issue, RedmineMetadata? meta) async {
    final effectiveMeta = meta ?? const RedmineMetadata();
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => IssueDetailScreen(
          initialIssue: issue,
          metadata: effectiveMeta,
        ),
      ),
    );
    if (changed == true) {
      widget.onMutated?.call();
      await _reloadAll();
    }
  }

  Future<void> _openQuickClose(RedmineIssue issue, RedmineMetadata meta) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CloseIssueSheet(issue: issue, metadata: meta),
      ),
    );
    if (changed == true) {
      widget.onMutated?.call();
      await _reloadAll();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final meta = _effectiveMetadata();
    final user = meta?.user;
    final projects = meta?.projects ?? const <RedmineProject>[];

    final rowLabel = _category == _MyTaskCategory.assigned
        ? s.myTasksRowAssigned
        : s.myTasksRowReported;
    final statusLabel = switch (_statusScope) {
      _MyTaskStatusScope.open => s.myTasksColOpen,
      _MyTaskStatusScope.closed => s.myTasksColClosed,
      _MyTaskStatusScope.total => s.myTasksColTotal,
    };

    final scopedAttCfs =
        (meta?.customFields ?? const <RedmineCustomFieldDef>[])
            .where((c) => c.isAttachment)
            .toList();
    final asFoundCf = findAsFoundPictureField(scopedAttCfs);
    final closedCf = findClosedPictureField(scopedAttCfs);
    final attIds = scopedAttCfs.map((c) => c.id).toSet();

    return Scaffold(
      appBar: AppBar(
        title: Text(s.myTasksTitle),
        actions: [
          IconButton(
            tooltip: s.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: (_loadingSummary || _loadingIssues) ? null : _reloadAll,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_offlineBanner)
            Container(
              width: double.infinity,
              color: const Color(0xFFFEF3C7),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(
                s.offlineBannerMsg,
                style: const TextStyle(fontSize: 12, color: Color(0xFF92400E)),
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _reloadAll,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                children: [
                  if (projects.isNotEmpty) ...[
                    DropdownButtonFormField<int?>(
                      key: ValueKey('my_tasks_project_$_selectedProjectId'),
                      isExpanded: true,
                      initialValue: _selectedProjectId != null &&
                              projects.any((p) => p.id == _selectedProjectId)
                          ? _selectedProjectId
                          : null,
                      decoration: InputDecoration(
                        labelText: s.projectLabel,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        isDense: true,
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      items: [
                        DropdownMenuItem<int?>(
                          value: null,
                          child: Text(
                            s.allProjects,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ...projects.map(
                          (p) => DropdownMenuItem<int?>(
                            value: p.id,
                            child: Text(
                              p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        setState(() => _selectedProjectId = v);
                        _reloadAll();
                      },
                    ),
                    const SizedBox(height: 10),
                  ],

                  // === Date Range Filter (Applies to Summary Table + Issue List) ===
                  _buildDateFilterPanel(s),
                  const SizedBox(height: 12),

                  // === Redmine Web-style Summary Table ===
                  Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                s.myTasksIssuesSection,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (user != null && user.displayName.isNotEmpty)
                                Expanded(
                                  child: Text(
                                    s.myTasksCurrentUser(user.displayName),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              if (_loadingSummary) ...[
                                const SizedBox(width: 8),
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Table(
                              border: TableBorder.all(
                                color: const Color(0xFFCBD5E1),
                                width: 1,
                              ),
                              columnWidths: const {
                                0: FlexColumnWidth(1.9),
                                1: FlexColumnWidth(1),
                                2: FlexColumnWidth(1),
                                3: FlexColumnWidth(1),
                              },
                              defaultVerticalAlignment:
                                  TableCellVerticalAlignment.middle,
                              children: [
                                TableRow(
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFF1F5F9),
                                  ),
                                  children: [
                                    const SizedBox(height: 36),
                                    _TableHeaderCell(s.myTasksColOpen),
                                    _TableHeaderCell(s.myTasksColClosed),
                                    _TableHeaderCell(s.myTasksColTotal),
                                  ],
                                ),
                                _buildSummaryRow(
                                  label: s.myTasksRowAssigned,
                                  category: _MyTaskCategory.assigned,
                                  openCount: _summary.assignedOpen,
                                  closedCount: _summary.assignedClosed,
                                  totalCount: _summary.assignedTotal,
                                ),
                                _buildSummaryRow(
                                  label: s.myTasksRowReported,
                                  category: _MyTaskCategory.reported,
                                  openCount: _summary.reportedOpen,
                                  closedCount: _summary.reportedClosed,
                                  totalCount: _summary.reportedTotal,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // === Active Selection Header + Sort Controls ===
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.myTasksListHeader(
                            rowLabel,
                            statusLabel,
                            _totalCount,
                          ),
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                      if (_loadingIssues && _issues.isNotEmpty)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      PopupMenuButton<IssueSortField>(
                        key: const ValueKey('my_tasks_sort_field_btn'),
                        tooltip: s.sortFieldTooltip,
                        initialValue: _sortField,
                        onSelected: (field) {
                          if (field == _sortField) return;
                          setState(() => _sortField = field);
                          _loadIssues(reset: true);
                        },
                        itemBuilder: (_) => [
                          for (final f in IssueSortField.values)
                            PopupMenuItem<IssueSortField>(
                              value: f,
                              child: Row(
                                children: [
                                  Icon(
                                    _sortField == f ? Icons.check : Icons.sort,
                                    size: 16,
                                    color: _sortField == f
                                        ? Theme.of(context).colorScheme.primary
                                        : const Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(s.sortFieldLabel(f)),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.sort,
                                size: 14,
                                color: Color(0xFF334155),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                s.sortByPrefix(s.sortFieldLabel(_sortField)),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              const Icon(
                                Icons.arrow_drop_down,
                                size: 16,
                                color: Color(0xFF475569),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: s.toggleSortDirectionTooltip,
                        child: InkWell(
                          key: const ValueKey('my_tasks_sort_dir_btn'),
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            setState(() => _sortDescending = !_sortDescending);
                            _loadIssues(reset: true);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              border:
                                  Border.all(color: const Color(0xFF93C5FD)),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _sortDescending
                                      ? Icons.arrow_downward
                                      : Icons.arrow_upward,
                                  size: 14,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  _sortDescending
                                      ? s.sortDescLabel
                                      : s.sortAscLabel,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color:
                                        Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // === Issue List / States ===
                  if (_loadingIssues && _issues.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 48),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_errorMsg != null && _issues.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 36),
                      child: Column(
                        children: [
                          Text(
                            s.loadFailed(_errorMsg!),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xFF475569)),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _reloadAll,
                            child: Text(s.retry),
                          ),
                        ],
                      ),
                    )
                  else if (_issues.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Center(
                        child: Text(
                          s.myTasksEmptyMsg,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFF64748B)),
                        ),
                      ),
                    )
                  else ...[
                    for (final issue in _issues) ...[
                      _buildIssueCard(
                        issue: issue,
                        meta: meta,
                        asFoundCf: asFoundCf,
                        closedCf: closedCf,
                        attIds: attIds,
                        s: s,
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (_hasMore)
                      Center(
                        child: TextButton(
                          onPressed: _loadingIssues
                              ? null
                              : () => _loadIssues(reset: false),
                          child: Text(
                            _loadingIssues
                                ? s.loadingMore
                                : s.loadMoreCount(_issues.length, _totalCount),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  TableRow _buildSummaryRow({
    required String label,
    required _MyTaskCategory category,
    required int openCount,
    required int closedCount,
    required int totalCount,
  }) {
    final isRowActive = _category == category;
    return TableRow(
      children: [
        InkWell(
          onTap: () => _selectCell(category, _MyTaskStatusScope.open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: isRowActive ? FontWeight.w700 : FontWeight.w500,
                color: isRowActive
                    ? Theme.of(context).colorScheme.primary
                    : const Color(0xFF1D4ED8),
              ),
            ),
          ),
        ),
        _buildCountCell(
          count: openCount,
          category: category,
          scope: _MyTaskStatusScope.open,
          cellKey: ValueKey('my_tasks_${category.name}_open'),
        ),
        _buildCountCell(
          count: closedCount,
          category: category,
          scope: _MyTaskStatusScope.closed,
          cellKey: ValueKey('my_tasks_${category.name}_closed'),
        ),
        _buildCountCell(
          count: totalCount,
          category: category,
          scope: _MyTaskStatusScope.total,
          cellKey: ValueKey('my_tasks_${category.name}_total'),
        ),
      ],
    );
  }

  Widget _buildCountCell({
    required int count,
    required _MyTaskCategory category,
    required _MyTaskStatusScope scope,
    required Key cellKey,
  }) {
    final selected = _category == category && _statusScope == scope;
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      key: cellKey,
      onTap: () => _selectCell(category, scope),
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        color: selected ? const Color(0xFFDBEAFE) : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: selected
              ? BoxDecoration(
                  color: primary,
                  borderRadius: BorderRadius.circular(12),
                )
              : null,
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : const Color(0xFF1D4ED8),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildIssueCard({
    required RedmineIssue issue,
    required RedmineMetadata? meta,
    required RedmineCustomFieldDef? asFoundCf,
    required RedmineCustomFieldDef? closedCf,
    required Set<int> attIds,
    required AppStrings s,
  }) {
    final hasAsFound =
        asFoundCf != null && issue.attachmentIdForCustomField(asFoundCf.id) != null;
    final hasClosed =
        closedCf != null && issue.attachmentIdForCustomField(closedCf.id) != null;
    final hasRegularImages = issue.attachments.any((a) => a.isImage);
    final displayCfs = issue.customFields
        .where((c) => !attIds.contains(c.id) && c.value.isNotEmpty)
        .take(3)
        .toList();

    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openDetail(issue, meta),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '#${issue.id}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        _TaskMiniBadge(
                          issue.status.name,
                          issue.isCompletedOrClosed
                              ? const Color(0xFF15803D)
                              : const Color(0xFFD97706),
                        ),
                        if (issue.priority.name.isNotEmpty)
                          _TaskMiniBadge(
                            issue.priority.name,
                            const Color(0xFF2563EB),
                          ),
                      ],
                    ),
                  ),
                  if (!issue.isCompletedOrClosed && meta != null) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => _openQuickClose(issue, meta),
                      icon: const Icon(Icons.camera_alt, size: 15),
                      label: Text(
                        s.quickCloseAction,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                issue.subject,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (issue.project.name.isNotEmpty)
                    _TaskPill(issue.project.name),
                  if (issue.tracker.name.isNotEmpty)
                    _TaskPill(issue.tracker.name),
                  if (issue.assignedTo != null &&
                      issue.assignedTo!.name.isNotEmpty)
                    _TaskPill(s.myTasksAssigneeChip(issue.assignedTo!.name)),
                  for (final cf in displayCfs)
                    _TaskPill('${cf.name}: ${cf.value}'),
                  if (hasAsFound)
                    _TaskMiniBadge(s.tagHasAsFound, const Color(0xFF0F766E)),
                  if (hasClosed)
                    _TaskMiniBadge(s.tagHasClosed, const Color(0xFF15803D)),
                  if (!hasAsFound && !hasClosed && hasRegularImages)
                    _TaskMiniBadge(
                      s.tagHasAttachments,
                      const Color(0xFF0284C7),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              _buildDatesSummaryBar(issue, s),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDatesSummaryBar(RedmineIssue issue, AppStrings s) {
    final primary = Theme.of(context).colorScheme.primary;
    final hasDateFilter = _hasDateRangeFilter;
    final highlightCreated =
        (hasDateFilter && _dateFilterField == IssueDateFilterField.createdOn) ||
        _sortField == IssueSortField.createdOn;
    final highlightDue =
        (hasDateFilter && _dateFilterField == IssueDateFilterField.dueDate) ||
        _sortField == IssueSortField.dueDate;
    final highlightUpdated =
        (hasDateFilter && _dateFilterField == IssueDateFilterField.updatedOn) ||
        _sortField == IssueSortField.updatedOn;

    TextStyle styleFor(bool highlighted) => TextStyle(
      fontSize: 11.5,
      fontWeight: highlighted ? FontWeight.w700 : FontWeight.w500,
      color: highlighted ? primary : const Color(0xFF475569),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 2,
        children: [
          Text(
            s.myTasksCreatedDateChip(
              formatLocalDateTimeOrDate(issue.createdOn),
            ),
            style: styleFor(highlightCreated),
          ),
          Text(
            s.myTasksDueDateChip(
              formatLocalDateTimeOrDate(issue.dueDate),
            ),
            style: styleFor(highlightDue),
          ),
          Text(
            s.myTasksUpdatedDateChip(
              formatLocalDateTimeOrDate(issue.effectiveUpdatedOn),
            ),
            style: styleFor(highlightUpdated),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCustomDateRange(AppStrings s) async {
    final now = _currentLocalTime();
    final first = DateTime(2020, 1, 1);
    final last = DateTime(now.year + 5, 12, 31);
    final defaultRange = DateTimeRange(
      start: DateTime(now.year, now.month, now.day).subtract(
        const Duration(days: 6),
      ),
      end: DateTime(now.year, now.month, now.day),
    );
    final picked = await showDateRangePicker(
      context: context,
      firstDate: first,
      lastDate: last,
      initialDateRange: _customDateRange ?? defaultRange,
      helpText: s.myTasksDatePickerHelp,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _customDateRange = picked;
      _datePreset = _MyTaskDatePreset.custom;
    });
    _reloadAll();
  }

  void _selectDatePreset(_MyTaskDatePreset preset, AppStrings s) {
    if (preset == _MyTaskDatePreset.custom) {
      _pickCustomDateRange(s);
      return;
    }
    if (_datePreset == preset) return;
    setState(() {
      _datePreset = preset;
    });
    _reloadAll();
  }

  Widget _buildDateFilterPanel(AppStrings s) {
    final primary = Theme.of(context).colorScheme.primary;
    final range = _resolveActiveDateRange();
    final hasDate = range.from != null;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                PopupMenuButton<IssueDateFilterField>(
                  key: const ValueKey('my_tasks_date_field_btn'),
                  initialValue: _dateFilterField,
                  onSelected: (field) {
                    if (field == _dateFilterField) return;
                    setState(() => _dateFilterField = field);
                    if (_hasDateRangeFilter) {
                      _reloadAll();
                    }
                  },
                  itemBuilder: (_) => [
                    for (final field in IssueDateFilterField.values)
                      PopupMenuItem<IssueDateFilterField>(
                        value: field,
                        child: Row(
                          children: [
                            Icon(
                              _dateFilterField == field
                                  ? Icons.check
                                  : Icons.date_range_outlined,
                              size: 16,
                              color: _dateFilterField == field
                                  ? primary
                                  : const Color(0xFF64748B),
                            ),
                            const SizedBox(width: 8),
                            Text(s.myTasksDateFieldLabel(field)),
                          ],
                        ),
                      ),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.date_range_outlined,
                          size: 14,
                          color: primary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          s.myTasksDateFilterPrefix(
                            s.myTasksDateFieldLabel(_dateFilterField),
                          ),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const Icon(
                          Icons.arrow_drop_down,
                          size: 16,
                          color: Color(0xFF475569),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (hasDate)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          border: Border.all(color: const Color(0xFF93C5FD)),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '${range.from} ~ ${range.to}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: primary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Tooltip(
                              message: s.myTasksDateRangeClearTooltip,
                              child: InkWell(
                                key: const ValueKey('my_tasks_date_clear_btn'),
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _selectDatePreset(
                                  _MyTaskDatePreset.all,
                                  s,
                                ),
                                child: Icon(
                                  Icons.close,
                                  size: 14,
                                  color: primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _buildDatePresetChip(
                  key: const ValueKey('my_tasks_date_preset_all'),
                  label: s.myTasksDatePresetAll,
                  selected: _datePreset == _MyTaskDatePreset.all,
                  onTap: () => _selectDatePreset(_MyTaskDatePreset.all, s),
                ),
                _buildDatePresetChip(
                  key: const ValueKey('my_tasks_date_preset_7d'),
                  label: s.myTasksDatePreset7d,
                  selected: _datePreset == _MyTaskDatePreset.last7Days,
                  onTap: () =>
                      _selectDatePreset(_MyTaskDatePreset.last7Days, s),
                ),
                _buildDatePresetChip(
                  key: const ValueKey('my_tasks_date_preset_30d'),
                  label: s.myTasksDatePreset30d,
                  selected: _datePreset == _MyTaskDatePreset.last30Days,
                  onTap: () =>
                      _selectDatePreset(_MyTaskDatePreset.last30Days, s),
                ),
                _buildDatePresetChip(
                  key: const ValueKey('my_tasks_date_preset_month'),
                  label: s.myTasksDatePresetThisMonth,
                  selected: _datePreset == _MyTaskDatePreset.thisMonth,
                  onTap: () =>
                      _selectDatePreset(_MyTaskDatePreset.thisMonth, s),
                ),
                _buildDatePresetChip(
                  key: const ValueKey('my_tasks_date_preset_custom'),
                  label: s.myTasksDatePresetCustom,
                  selected: _datePreset == _MyTaskDatePreset.custom,
                  onTap: () => _selectDatePreset(_MyTaskDatePreset.custom, s),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDatePresetChip({
    required Key key,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? primary : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? primary : const Color(0xFFE2E8F0),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? Colors.white : const Color(0xFF334155),
          ),
        ),
      ),
    );
  }
}

class _TableHeaderCell extends StatelessWidget {
  final String text;
  const _TableHeaderCell(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
      child: Text(
        text,
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: Color(0xFF1E293B),
        ),
      ),
    );
  }
}

class _TaskMiniBadge extends StatelessWidget {
  final String text;
  final Color color;
  const _TaskMiniBadge(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _TaskPill extends StatelessWidget {
  final String text;
  const _TaskPill(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, color: Color(0xFF334155)),
      ),
    );
  }
}
