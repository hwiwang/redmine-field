import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/redmine_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../utils/journal_formatter.dart';
import '../../utils/redmine_validation_helper.dart';
import '../widgets/searchable_picker_sheet.dart';
import 'close_issue_sheet.dart';
import 'create_issue_screen.dart';
import 'help_about_screen.dart';
import 'issue_detail_screen.dart';
import 'my_tasks_screen.dart';
import 'outbox_screen.dart';
import 'servers_screen.dart';
import 'settings_screen.dart';

class IssueListScreen extends ConsumerStatefulWidget {
  const IssueListScreen({super.key});

  @override
  ConsumerState<IssueListScreen> createState() => _IssueListScreenState();
}

class _IssueListScreenState extends ConsumerState<IssueListScreen> {
  final _searchCtrl = TextEditingController();
  IssueFilter _filter = const IssueFilter(statusId: 'open');
  List<RedmineIssue> _issues = const [];
  int _totalCount = 0;
  int _serverTotalCount = 0;
  int _nextServerOffset = 0;
  bool _isSearchFiltered = false;
  int _loadEpoch = 0;
  bool _loadingIssues = false;
  bool _filtersExpanded = false;
  bool _offlineBanner = false;
  String? _errorMsg;
  String? _loadedServerId;
  String? _clearingForServerId;
  bool _hasMore = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadIssues({
    bool reset = true,
    bool allowProject404Fallback = true,
  }) async {
    final server = ref.read(activeServerProvider);
    final client = ref.read(apiClientProvider);
    if (server == null || client == null) return;

    final epoch = ++_loadEpoch;
    final activeFilter = _filter;

    setState(() {
      _loadingIssues = true;
      _errorMsg = null;
      _offlineBanner = false;
    });

    final offset = reset ? 0 : _nextServerOffset;
    final isDefaultCacheable = !activeFilter.hasActiveFilters &&
        activeFilter.sortField == IssueSortField.id &&
        activeFilter.sortDescending;
    final cacheKey =
        '${server.id}::${activeFilter.projectId ?? "all"}::${activeFilter.statusId}';

    try {
      final page =
          await client.fetchIssues(activeFilter, offset: offset, limit: 25);
      if (!mounted || epoch != _loadEpoch) return;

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
      final priorities =
          ref.read(metadataProvider).valueOrNull?.priorities ?? const [];
      final merged = !page.hasMore
          ? sortIssuesLocally(
              rawMerged,
              sortField: activeFilter.sortField,
              sortDescending: activeFilter.sortDescending,
              priorities: priorities,
            )
          : rawMerged;

      if (reset && isDefaultCacheable) {
        await ref
            .read(appDatabaseProvider)
            .saveIssuesCache(cacheKey, server.id, merged);
      }
      if (!mounted || epoch != _loadEpoch) return;
      setState(() {
        _issues = merged;
        _nextServerOffset = page.nextServerOffset;
        _serverTotalCount = page.serverTotalCount;
        _isSearchFiltered = page.isSearchFiltered;
        _totalCount = page.isSearchFiltered ? merged.length : page.totalCount;
        _hasMore = page.hasMore;
        _loadingIssues = false;
      });
    } catch (e) {
      if (!mounted || epoch != _loadEpoch) return;
      if (reset &&
          allowProject404Fallback &&
          activeFilter.projectId != null &&
          isRedmineNotFoundError(e)) {
        final nextFilter = activeFilter.copyWith(
          clearProject: true,
          clearCustomFieldFilters: true,
        );
        setState(() {
          _filter = nextFilter;
        });
        await ref.read(serversProvider.notifier).setLastProject(server.id, null);
        if (!mounted || epoch != _loadEpoch) return;
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(
            content: Text(AppStrings.of(context).projectNotFoundFallbackMsg),
          ),
        );
        await _loadIssues(reset: true, allowProject404Fallback: false);
        return;
      }

      final cached = isDefaultCacheable
          ? await ref.read(appDatabaseProvider).loadIssuesCache(cacheKey)
          : const <RedmineIssue>[];
      if (!mounted || epoch != _loadEpoch) return;
      final s = AppStrings.of(context);
      setState(() {
        _loadingIssues = false;
        if (cached.isNotEmpty && reset) {
          _issues = cached;
          _totalCount = cached.length;
          _serverTotalCount = cached.length;
          _nextServerOffset = cached.length;
          _isSearchFiltered = false;
          _hasMore = false;
          _offlineBanner = true;
        } else {
          _errorMsg = formatRedmineErrorMessage(e, s);
        }
      });
    }
  }

  void _clearAllFilters() {
    _searchCtrl.clear();
    setState(() {
      _filter = _filter.copyWith(
        searchQuery: '',
        clearCustomFieldFilters: true,
        clearTracker: true,
        clearPriority: true,
      );
    });
    _loadIssues(reset: true);
  }

  String _activeFilterSummaryText(RedmineMetadata? meta) {
    final parts = <String>[];
    final q = _filter.searchQuery.trim();
    if (q.isNotEmpty) {
      parts.add('"$q"');
    }
    _filter.customFieldFilters.forEach((key, val) {
      final trimmed = val.trim();
      if (trimmed.isEmpty) return;
      final id = int.tryParse(key.replaceFirst('cf_', ''));
      final cfName = meta?.customFields
              .cast<RedmineCustomFieldDef?>()
              .firstWhere((c) => c?.id == id, orElse: () => null)
              ?.name ??
          key;
      parts.add('$cfName: $trimmed');
    });
    return parts.join(' · ');
  }

  void _scheduleResetForPendingServer(String targetServerId) {
    if (_clearingForServerId == targetServerId) return;
    _clearingForServerId = targetServerId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentServer = ref.read(activeServerProvider);
      if (currentServer?.id != targetServerId) return;
      if (_loadedServerId == targetServerId) return;
      _loadEpoch++;
      _loadedServerId = null;
      _searchCtrl.clear();
      setState(() {
        _issues = const [];
        _errorMsg = null;
        _offlineBanner = false;
        _totalCount = 0;
        _serverTotalCount = 0;
        _nextServerOffset = 0;
        _hasMore = false;
        _isSearchFiltered = false;
        _loadingIssues = false;
        _filter = const IssueFilter(statusId: 'open');
      });
    });
  }

  void _syncServerAndInitialLoad(
    ServerConnection? server,
    RedmineMetadata? meta,
  ) {
    if (server == null || meta == null) return;
    if (_loadedServerId != server.id) {
      _loadedServerId = server.id;
      _clearingForServerId = null;
      final defaultProject = (server.lastProjectId != null &&
              meta.projects.any((p) => p.id == server.lastProjectId))
          ? server.lastProjectId
          : (meta.projects.isNotEmpty ? meta.projects.first.id : null);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (ref.read(activeServerProvider)?.id != server.id) return;
        _searchCtrl.clear();
        setState(() {
          _filter = IssueFilter(
            projectId: defaultProject,
            statusId: 'open',
          );
        });
        _loadIssues(reset: true);
      });
    }
  }

  Future<void> _openCreateIssue(RedmineMetadata? meta) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CreateIssueScreen(
          metadata: meta,
          initialProjectId: _filter.projectId,
        ),
      ),
    );
    if (changed == true) {
      await _loadIssues(reset: true);
    }
  }

  Future<void> _openQuickClose(
    RedmineIssue issue,
    RedmineMetadata meta,
  ) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CloseIssueSheet(issue: issue, metadata: meta),
      ),
    );
    if (changed == true) {
      await _loadIssues(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final server = ref.watch(activeServerProvider);
    final metaAsync = ref.watch(metadataProvider);
    final outbox = ref.watch(outboxProvider);

    final rawMeta = metaAsync.valueOrNull;
    final isMetaReadyForServer = server != null &&
        !metaAsync.isLoading &&
        rawMeta != null &&
        (rawMeta.serverId == null || rawMeta.serverId == server.id);
    final meta = isMetaReadyForServer ? rawMeta : null;
    if (server != null) {
      if (meta == null) {
        if (_loadedServerId != null && _loadedServerId != server.id) {
          _scheduleResetForPendingServer(server.id);
        }
      } else {
        _syncServerAndInitialLoad(server, meta);
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: InkWell(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ServersScreen()),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  server?.name ?? s.appTitle,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: s.myTasksTooltip,
            icon: const Icon(Icons.assignment_ind_outlined),
            onPressed: () async {
              var mutated = false;
              await Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => MyTasksScreen(
                    metadata: meta,
                    onMutated: () => mutated = true,
                  ),
                ),
              );
              if (mutated && mounted) {
                await _loadIssues(reset: true);
              }
            },
          ),
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                tooltip: s.outboxTooltip,
                icon: const Icon(Icons.outbox_outlined),
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const OutboxScreen()),
                  );
                  await _loadIssues(reset: true);
                },
              ),
              if (outbox.isNotEmpty)
                Positioned(
                  right: 6,
                  top: 6,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${outbox.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          IconButton(
            tooltip: s.settingsTooltip,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          IconButton(
            tooltip: s.helpTooltip,
            icon: const Icon(Icons.help_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const HelpAboutScreen()),
            ),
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
          _buildTopFilterHeader(meta, s),
          if (_filtersExpanded && meta != null) _buildExpandedFilters(meta, s),
          Expanded(
            child: metaAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.cloud_off,
                        size: 48,
                        color: Color(0xFF94A3B8),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        s.metadataLoadError(formatRedmineErrorMessage(err, s)),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () => ref.invalidate(metadataProvider),
                            child: Text(s.retryConnection),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ServersScreen(),
                              ),
                            ),
                            child: Text(s.checkServerConfig),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              data: (loadedMeta) {
                if (meta == null || loadedMeta == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                return _buildIssuesBody(meta, s);
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateIssue(meta),
        icon: const Icon(Icons.add_a_photo),
        label: Text(s.fabReportIssue),
      ),
    );
  }

  Widget _buildTopFilterHeader(RedmineMetadata? meta, AppStrings s) {
    final server = ref.read(activeServerProvider);
    final effectiveProjectId = (meta != null &&
            _filter.projectId != null &&
            meta.projects.any((p) => p.id == _filter.projectId))
        ? _filter.projectId
        : null;
    final countText = _isSearchFiltered
        ? s.matchedIssuesCount(_issues.length, hasMore: _hasMore)
        : s.totalIssuesCount(_totalCount);

    return Container(
      color: const Color(0xFFF8FAFC),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        children: [
          Row(
            children: [
              if (meta != null)
                Expanded(
                  child: DropdownButtonFormField<int?>(
                    key: ValueKey(
                      'list_proj_${server?.id ?? "none"}_$effectiveProjectId',
                    ),
                    initialValue: effectiveProjectId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: s.projectLabel,
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      border: const OutlineInputBorder(),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    items: [
                      DropdownMenuItem<int?>(
                        value: null,
                        child: Text(
                          s.allProjects,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ...meta.projects.map(
                        (p) => DropdownMenuItem<int?>(
                          value: p.id,
                          child: Text(p.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      setState(() {
                        _filter = v == null
                            ? _filter.copyWith(
                                clearProject: true,
                                clearCustomFieldFilters: true,
                              )
                            : _filter.copyWith(
                                projectId: v,
                                clearCustomFieldFilters: true,
                              );
                      });
                      final server = ref.read(activeServerProvider);
                      if (server != null) {
                        ref
                            .read(serversProvider.notifier)
                            .setLastProject(server.id, v);
                      }
                      _loadIssues(reset: true);
                    },
                  ),
                ),
              const SizedBox(width: 8),
              SizedBox(
                width: 124,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('list_status_${_filter.statusId}'),
                  isExpanded: true,
                  initialValue: _filter.statusId,
                  decoration: InputDecoration(
                    labelText: s.statusLabel,
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    border: const OutlineInputBorder(),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'open',
                      child: Text(
                        s.statusOpen,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: '*',
                      child: Text(
                        s.statusAll,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    DropdownMenuItem(
                      value: 'closed',
                      child: Text(
                        s.statusClosed,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (meta != null)
                      ...meta.statuses.map(
                        (st) => DropdownMenuItem(
                          value: '${st.id}',
                          child: Text(st.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _filter = _filter.copyWith(statusId: v));
                    _loadIssues(reset: true);
                  },
                ),
              ),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  IconButton(
                    tooltip: _filtersExpanded
                        ? s.collapseFiltersTooltip
                        : s.expandFiltersTooltip,
                    icon: Icon(
                      _filtersExpanded ? Icons.filter_alt_off : Icons.filter_alt,
                    ),
                    onPressed: () =>
                        setState(() => _filtersExpanded = !_filtersExpanded),
                  ),
                  if (_filter.hasActiveFilters)
                    const Positioned(
                      right: 8,
                      top: 8,
                      child: CircleAvatar(
                        radius: 4,
                        backgroundColor: Color(0xFFDC2626),
                      ),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Compact sort bar (works before and after filtering/searching)
          Row(
            children: [
              PopupMenuButton<IssueSortField>(
                key: const ValueKey('issue_list_sort_field_btn'),
                tooltip: s.sortFieldTooltip,
                initialValue: _filter.sortField,
                onSelected: (field) {
                  if (field == _filter.sortField) return;
                  setState(() => _filter = _filter.copyWith(sortField: field));
                  _loadIssues(reset: true);
                },
                itemBuilder: (_) => [
                  for (final f in IssueSortField.values)
                    PopupMenuItem<IssueSortField>(
                      value: f,
                      child: Row(
                        children: [
                          Icon(
                            _filter.sortField == f ? Icons.check : Icons.sort,
                            size: 16,
                            color: _filter.sortField == f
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
                        s.sortByPrefix(s.sortFieldLabel(_filter.sortField)),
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
                  key: const ValueKey('issue_list_sort_dir_btn'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    setState(
                      () => _filter = _filter.copyWith(
                        sortDescending: !_filter.sortDescending,
                      ),
                    );
                    _loadIssues(reset: true);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFF6FF),
                      border: Border.all(color: const Color(0xFF93C5FD)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _filter.sortDescending
                              ? Icons.arrow_downward
                              : Icons.arrow_upward,
                          size: 14,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          _filter.sortDescending
                              ? s.sortDescLabel
                              : s.sortAscLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  countText,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          if (!_filtersExpanded && _filter.hasActiveFilters) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFEEF2FF),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.activeFilterSummary(_activeFilterSummaryText(meta)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF1E3A8A),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    key: const ValueKey('issue_list_clear_filters_btn'),
                    onTap: _clearAllFilters,
                    child: Text(
                      s.clearAllFiltersBtn,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFDC2626),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildExpandedFilters(RedmineMetadata meta, AppStrings s) {
    final scopedCfs = meta
        .customFieldsForProjectAndTracker(
          projectId: _filter.projectId,
          trackerId: _filter.trackerId,
        )
        .where((c) => !c.isAttachment)
        .toList();

    return Container(
      width: double.infinity,
      color: const Color(0xFFF1F5F9),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: s.searchHint,
                    border: const OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            tooltip: s.clearSearchTooltip,
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(
                                () => _filter = _filter.copyWith(searchQuery: ''),
                              );
                              _loadIssues(reset: true);
                            },
                          )
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (v) {
                    setState(() => _filter = _filter.copyWith(searchQuery: v));
                    _loadIssues(reset: true);
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  setState(
                    () =>
                        _filter = _filter.copyWith(searchQuery: _searchCtrl.text),
                  );
                  _loadIssues(reset: true);
                },
                child: Text(s.applyFilterButton),
              ),
            ],
          ),
          if (scopedCfs.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: scopedCfs.map((cf) {
                final key = 'cf_${cf.id}';
                final activeVal = _filter.customFieldFilters[key] ?? '';
                return FilterChip(
                  selected: activeVal.isNotEmpty,
                  label: Text(
                    activeVal.isEmpty ? cf.name : '${cf.name}: $activeVal',
                  ),
                  onSelected: (_) async {
                    if (cf.isList && cf.possibleValues.isNotEmpty) {
                      final picked = await showSearchablePickerSheet(
                        context: context,
                        title: s.filterByCfTitle(cf.name),
                        options: cf.possibleValues.map((e) => e.value).toList(),
                        currentValue: activeVal,
                      );
                      if (picked != null) {
                        final next =
                            Map<String, String>.from(_filter.customFieldFilters);
                        if (picked.isEmpty) {
                          next.remove(key);
                        } else {
                          next[key] = picked;
                        }
                        setState(
                          () => _filter =
                              _filter.copyWith(customFieldFilters: next),
                        );
                        _loadIssues(reset: true);
                      }
                    }
                  },
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildIssuesBody(RedmineMetadata meta, AppStrings s) {
    if (_loadingIssues && _issues.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_errorMsg != null && _issues.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 40,
                color: Color(0xFF94A3B8),
              ),
              const SizedBox(height: 10),
              Text(
                s.issuesLoadFailed('$_errorMsg'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => _loadIssues(reset: true),
                child: Text(s.retry),
              ),
            ],
          ),
        ),
      );
    }
    if (_issues.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _loadIssues(reset: true),
        child: ListView(
          children: [
            const SizedBox(height: 100),
            Center(
              child: Text(
                s.emptyIssuesMsg,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF64748B)),
              ),
            ),
          ],
        ),
      );
    }

    final scopedAttCfs = meta.customFields.where((c) => c.isAttachment).toList();
    final asFoundCf = findAsFoundPictureField(scopedAttCfs);
    final closedCf = findClosedPictureField(scopedAttCfs);
    final attIds = scopedAttCfs.map((c) => c.id).toSet();

    return RefreshIndicator(
      onRefresh: () => _loadIssues(reset: true),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 88),
        itemCount: _issues.length + (_hasMore ? 1 : 0),
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          if (idx >= _issues.length) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Center(
                child: TextButton(
                  onPressed:
                      _loadingIssues ? null : () => _loadIssues(reset: false),
                  child: Text(
                    _loadingIssues
                        ? s.loadingMore
                        : (_isSearchFiltered
                            ? s.loadMoreSearchMatches(
                                _issues.length,
                                _nextServerOffset,
                                _serverTotalCount,
                              )
                            : s.loadMoreCount(_issues.length, _totalCount)),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            );
          }

          final issue = _issues[idx];
          final hasAsFound = asFoundCf != null &&
              issue.attachmentIdForCustomField(asFoundCf.id) != null;
          final hasClosed = closedCf != null &&
              issue.attachmentIdForCustomField(closedCf.id) != null;
          final hasRegularImages = issue.attachments.any((a) => a.isImage);
          final displayCfs = issue.customFields
              .where((c) => !attIds.contains(c.id) && c.value.isNotEmpty)
              .take(3)
              .toList();
          final String? sortTimeChip = switch (_filter.sortField) {
            IssueSortField.updatedOn when issue.effectiveUpdatedOn.isNotEmpty =>
              s.issueUpdatedAtChip(
                formatLocalJournalTime(issue.effectiveUpdatedOn),
              ),
            IssueSortField.createdOn when issue.createdOn.trim().isNotEmpty =>
              s.issueCreatedAtChip(formatLocalJournalTime(issue.createdOn)),
            IssueSortField.dueDate when issue.dueDate.trim().isNotEmpty =>
              s.myTasksDueDateChip(issue.dueDate),
            _ => null,
          };

          return Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final changed = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        IssueDetailScreen(initialIssue: issue, metadata: meta),
                  ),
                );
                if (changed == true) {
                  await _loadIssues(reset: true);
                }
              },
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
                              _MiniBadge(
                                issue.status.name,
                                issue.isCompletedOrClosed
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFD97706),
                              ),
                              if (issue.priority.name.isNotEmpty)
                                _MiniBadge(
                                  issue.priority.name,
                                  const Color(0xFF2563EB),
                                ),
                            ],
                          ),
                        ),
                        if (!issue.isCompletedOrClosed) ...[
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
                    if (displayCfs.isNotEmpty ||
                        sortTimeChip != null ||
                        hasAsFound ||
                        hasClosed ||
                        hasRegularImages) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (sortTimeChip != null) _CfPill(sortTimeChip),
                          for (final cf in displayCfs)
                            _CfPill('${cf.name}: ${cf.value}'),
                          if (hasAsFound)
                            _MiniBadge(
                              s.tagHasAsFound,
                              const Color(0xFF0F766E),
                            ),
                          if (hasClosed)
                            _MiniBadge(
                              s.tagHasClosed,
                              const Color(0xFF15803D),
                            ),
                          if (!hasAsFound && !hasClosed && hasRegularImages)
                            _MiniBadge(
                              s.tagHasAttachments,
                              const Color(0xFF0284C7),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  final String text;
  final Color color;
  const _MiniBadge(this.text, this.color);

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

class _CfPill extends StatelessWidget {
  final String text;
  const _CfPill(this.text);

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
