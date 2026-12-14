import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/site_script_models.dart';
import '../../services/site_script/site_script_engine.dart';

class SiteScriptDebugActionButton extends StatelessWidget {
  final String serverId;
  final int? projectId;
  final int? trackerId;
  final bool isNewIssue;
  final List<SiteScript> scripts;
  final SiteScriptEffects? effects;

  const SiteScriptDebugActionButton({
    super.key,
    required this.serverId,
    required this.projectId,
    required this.trackerId,
    required this.isNewIssue,
    required this.scripts,
    required this.effects,
  });

  @override
  Widget build(BuildContext context) {
    final skippedCount = effects?.skippedScriptCount ??
        scripts.where((s) => s.status != SiteScriptStatus.supported).length;
    return IconButton(
      tooltip: '站点脚本调试 (Debug)',
      icon: Stack(
        clipBehavior: Clip.none,
        children: [
          const Icon(Icons.bug_report_outlined),
          if (skippedCount > 0)
            Positioned(
              right: -4,
              top: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '$skippedCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
      onPressed: () => showSiteScriptDebugSheet(
        context: context,
        serverId: serverId,
        projectId: projectId,
        trackerId: trackerId,
        isNewIssue: isNewIssue,
        scripts: scripts,
        effects: effects,
      ),
    );
  }
}

Future<void> showSiteScriptDebugSheet({
  required BuildContext context,
  required String serverId,
  required int? projectId,
  required int? trackerId,
  required bool isNewIssue,
  required List<SiteScript> scripts,
  required SiteScriptEffects? effects,
}) {
  final entries = effects != null && effects.diagnostics.isNotEmpty
      ? effects.diagnostics
      : scripts
          .map((s) => SiteScriptDiagnostic(
                scriptHash: s.scriptHash,
                status: s.status,
                reason: s.reason,
                source: s.source,
              ))
          .toList();

  final activeCount =
      entries.where((e) => e.status == SiteScriptStatus.supported).length;
  final skippedCount = entries.length - activeCount;

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetCtx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.45,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                const Icon(Icons.bug_report_outlined, size: 20),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '站点脚本调试 (Debug)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Server: ${serverId.isEmpty ? "-" : serverId} · Project: ${projectId ?? "-"} · Tracker: ${trackerId ?? "-"} · ${isNewIssue ? "New" : "Edit"}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _CountPill(
                      label: '总计 ${entries.length}',
                      bg: const Color(0xFFF1F5F9),
                      fg: const Color(0xFF334155),
                    ),
                    _CountPill(
                      label: '已启用 $activeCount',
                      bg: const Color(0xFFDCFCE7),
                      fg: const Color(0xFF166534),
                    ),
                    _CountPill(
                      label: '失败跳过 $skippedCount',
                      bg: skippedCount > 0
                          ? const Color(0xFFFEE2E2)
                          : const Color(0xFFF1F5F9),
                      fg: skippedCount > 0
                          ? const Color(0xFF991B1B)
                          : const Color(0xFF475569),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 16),
          Expanded(
            child: entries.isEmpty
                ? const Center(
                    child: Text(
                      '当前项目暂无提取到站点脚本',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                  )
                : ListView.separated(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, idx) {
                      final diag = entries[idx];
                      final ok = diag.status == SiteScriptStatus.supported;
                      final shortHash = diag.scriptHash.length > 8
                          ? diag.scriptHash.substring(0, 8)
                          : diag.scriptHash;
                      return Container(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: ok
                                ? const Color(0xFFBBF7D0)
                                : const Color(0xFFFECACA),
                          ),
                          borderRadius: BorderRadius.circular(10),
                          color: Colors.white,
                        ),
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                _CountPill(
                                  label: ok ? '已启用' : '失败跳过',
                                  bg: ok
                                      ? const Color(0xFFDCFCE7)
                                      : const Color(0xFFFEE2E2),
                                  fg: ok
                                      ? const Color(0xFF166534)
                                      : const Color(0xFF991B1B),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '#${idx + 1} · $shortHash',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  icon: const Icon(Icons.copy, size: 15),
                                  label: const Text('复制源码'),
                                  onPressed: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: diag.source),
                                    );
                                    if (sheetCtx.mounted) {
                                      ScaffoldMessenger.of(sheetCtx)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text('已复制脚本源码'),
                                          duration: Duration(seconds: 1),
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                            if (!ok && (diag.reason ?? '').isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: SelectableText(
                                  '失败原因: ${diag.reason}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF991B1B),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(maxHeight: 260),
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: SingleChildScrollView(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: SelectableText(
                                    diag.source.isEmpty
                                        ? '(源码为空)'
                                        : diag.source,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 11.5,
                                      height: 1.35,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
  );
}

class _CountPill extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;

  const _CountPill({
    required this.label,
    required this.bg,
    required this.fg,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
