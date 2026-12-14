import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/form_rule_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';

class FormRulesScreen extends ConsumerStatefulWidget {
  const FormRulesScreen({super.key});

  @override
  ConsumerState<FormRulesScreen> createState() => _FormRulesScreenState();
}

class _FormRulesScreenState extends ConsumerState<FormRulesScreen> {
  bool _busy = false;

  Future<void> _showImportJsonDialog() async {
    final s = AppStrings.of(context);
    final textCtrl = TextEditingController();

    // Try auto-filling from clipboard if it contains JSON
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (clip != null && clip.text != null && clip.text!.trim().startsWith('{') ||
        (clip?.text?.trim().startsWith('[') ?? false)) {
      textCtrl.text = clip!.text!.trim();
    }

    if (!mounted) return;

    final imported = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          title: Text(s.importRulesFromJson),
          content: SizedBox(
            width: 500,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '请粘贴包含 ruleset 的 JSON 配置（支持单个 RuleSet 对象或数组）：',
                    style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: textCtrl,
                    maxLines: 8,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                    decoration: InputDecoration(
                      hintText: '{\n  "id": "pmma_rules",\n  "name": "PMMA Rules",\n  ...\n}',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.content_paste),
                        tooltip: '从剪贴板粘贴',
                        onPressed: () async {
                          final data = await Clipboard.getData(Clipboard.kTextPlain);
                          if (data != null && data.text != null) {
                            textCtrl.text = data.text!;
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('取消'),
            ),
            ElevatedButton(
              onPressed: () {
                final txt = textCtrl.text.trim();
                if (txt.isEmpty) return;
                Navigator.of(dialogCtx).pop(true);
              },
              child: const Text('导入'),
            ),
          ],
        );
      },
    );

    if (imported == true && mounted) {
      final txt = textCtrl.text.trim();
      setState(() => _busy = true);
      try {
        final count = await ref.read(formRulesProvider.notifier).importRulesFromJson(txt);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${s.rulesImportSuccess} ($count 套规则)')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('导入失败: $e'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _showSyncUrlDialog() async {
    final s = AppStrings.of(context);
    final urlCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        return AlertDialog(
          title: Text(s.syncRulesFromUrl),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '输入远程规则配置 JSON 文件的 HTTP/HTTPS 地址：',
                  style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: urlCtrl,
                  decoration: InputDecoration(
                    labelText: '订阅 URL',
                    hintText: 'https://example.com/rules/pmma_cascade_rules.json',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.content_paste),
                      tooltip: '从剪贴板粘贴',
                      onPressed: () async {
                        final data = await Clipboard.getData(Clipboard.kTextPlain);
                        if (data != null && data.text != null) {
                          urlCtrl.text = data.text!.trim();
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('取消'),
            ),
            ElevatedButton(
              onPressed: () {
                final u = urlCtrl.text.trim();
                if (u.isEmpty) return;
                Navigator.of(dialogCtx).pop(true);
              },
              child: const Text('同步'),
            ),
          ],
        );
      },
    );

    if (confirmed == true && mounted) {
      final u = urlCtrl.text.trim();
      setState(() => _busy = true);
      try {
        final count = await ref.read(formRulesProvider.notifier).syncRulesFromUrl(u);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${s.rulesSyncSuccess} ($count 套规则)')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('同步失败: $e'),
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _confirmClearAll() async {
    final s = AppStrings.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text(s.clearAllRules),
        content: Text(s.clearAllRulesConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('确定清空'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await ref.read(formRulesProvider.notifier).clearAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.rulesClearedSuccess)),
        );
      }
    }
  }

  void _showRuleSetDetails(BuildContext context, ProjectFormRuleSet ruleSet) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          builder: (_, scrollCtrl) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: ListView(
                controller: scrollCtrl,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          ruleSet.name,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  const Divider(),
                  ListTile(
                    dense: true,
                    title: const Text('适用服务器'),
                    subtitle: Text(
                      (ruleSet.serverUrlPattern ?? '').isEmpty
                          ? '任意服务器'
                          : ruleSet.serverUrlPattern!,
                    ),
                  ),
                  ListTile(
                    dense: true,
                    title: const Text('适用项目标识'),
                    subtitle: Text(
                      (ruleSet.projectIdentifier ?? '').isEmpty
                          ? '任意项目'
                          : ruleSet.projectIdentifier!,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '级联筛选规则 (${ruleSet.cascadeRules.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (ruleSet.cascadeRules.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('无级联规则', style: TextStyle(color: Colors.grey)),
                    ),
                  for (final cr in ruleSet.cascadeRules) ...[
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('父字段: ${cr.parentField.label}'),
                            Text('子字段: ${cr.targetField.label}'),
                            Text('前缀匹配模式: ${cr.prefixTemplate}'),
                            Text('父字段变化重置子字段: ${cr.clearOnParentChange ? "是" : "否"}'),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    '自动填充与只读规则 (${ruleSet.lookupRules.length})',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  if (ruleSet.lookupRules.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('无自动填充规则', style: TextStyle(color: Colors.grey)),
                    ),
                  for (final lr in ruleSet.lookupRules) ...[
                    Card(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('来源字段: ${lr.sourceField.label}'),
                            Text('填充目标字段: ${lr.targetField.label}'),
                            Text('目标设为只读: ${lr.makeTargetReadonly ? "是" : "否"}'),
                            Text('字典映射词条数: ${lr.lookupMap.length} 条'),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final ruleSets = ref.watch(formRulesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.formRulesScreenTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.paste),
            tooltip: s.importRulesFromJson,
            onPressed: _busy ? null : _showImportJsonDialog,
          ),
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: s.syncRulesFromUrl,
            onPressed: _busy ? null : _showSyncUrlDialog,
          ),
          if (ruleSets.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: s.clearAllRules,
              onPressed: _busy ? null : _confirmClearAll,
            ),
        ],
      ),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : ruleSets.isEmpty
              ? _buildEmptyState(context, s)
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: ruleSets.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final rs = ruleSets[index];
                    return _buildRuleCard(context, rs);
                  },
                ),
    );
  }

  Widget _buildEmptyState(BuildContext context, AppStrings s) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.rule_folder_outlined,
              size: 64,
              color: Color(0xFF94A3B8),
            ),
            const SizedBox(height: 16),
            Text(
              s.noFormRulesFound,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF64748B),
                fontSize: 14,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                ElevatedButton.icon(
                  icon: const Icon(Icons.paste, size: 18),
                  label: Text(s.importRulesFromJson),
                  onPressed: _showImportJsonDialog,
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.sync, size: 18),
                  label: Text(s.syncRulesFromUrl),
                  onPressed: _showSyncUrlDialog,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRuleCard(BuildContext context, ProjectFormRuleSet ruleSet) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _showRuleSetDetails(context, ruleSet),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary.withAlpha(25),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.schema_outlined,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ruleSet.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (ruleSet.id.isNotEmpty)
                          Text(
                            'ID: ${ruleSet.id}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20),
                    color: const Color(0xFF94A3B8),
                    onPressed: () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('删除规则集'),
                          content: Text('确定要删除 "${ruleSet.name}" 吗？'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text('取消'),
                            ),
                            ElevatedButton(
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: const Text('删除'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true && mounted) {
                        await ref.read(formRulesProvider.notifier).deleteRuleSet(ruleSet.id);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _RuleChip(
                    icon: Icons.dns_outlined,
                    label: (ruleSet.serverUrlPattern ?? '').isEmpty
                        ? '全服务器'
                        : ruleSet.serverUrlPattern!,
                  ),
                  _RuleChip(
                    icon: Icons.folder_outlined,
                    label: (ruleSet.projectIdentifier ?? '').isEmpty
                        ? '全项目'
                        : ruleSet.projectIdentifier!,
                  ),
                  _RuleChip(
                    icon: Icons.alt_route,
                    label: '${ruleSet.cascadeRules.length} 级联',
                  ),
                  _RuleChip(
                    icon: Icons.auto_fix_high,
                    label: '${ruleSet.lookupRules.length} 自动填充',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RuleChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _RuleChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: const Color(0xFF475569)),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              color: Color(0xFF334155),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}
