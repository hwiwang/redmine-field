import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../data/api/redmine_api_client.dart';
import '../../data/models/redmine_models.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import '../../utils/redmine_validation_helper.dart';
import 'help_about_screen.dart';

class ServersScreen extends ConsumerWidget {
  final RedmineApiClient Function(ServerConnection server)? clientFactory;

  const ServersScreen({super.key, this.clientFactory});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serversAsync = ref.watch(serversProvider);
    final str = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(str.serversScreenTitle),
        actions: [
          buildLanguageMenuButton(context, ref),
          IconButton(
            tooltip: str.addServer,
            icon: const Icon(Icons.add),
            onPressed: () => _openEditor(context, ref, null),
          ),
        ],
      ),
      body: serversAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text(str.loadFailedPrefix('$err'))),
        data: (servers) {
          if (servers.isEmpty) {
            return _EmptyServersGuide(
              onQuickAdd: (tpl) => _openEditor(
                context,
                ref,
                ServerConnection(
                  id: const Uuid().v4(),
                  name: tpl.name,
                  baseUrl: tpl.baseUrl,
                  isDefault: true,
                ),
              ),
              onCustomAdd: () => _openEditor(context, ref, null),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: servers.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, idx) {
              final s = servers[idx];
              return Card(
                child: ListTile(
                  leading: Icon(
                    s.isDefault ? Icons.check_circle : Icons.dns_outlined,
                    color: s.isDefault
                        ? Colors.green
                        : Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(
                    s.name,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${s.normalizedBaseUrl}\n'
                    '${s.authType == ServerAuthType.apiKey ? str.apiKeyAuthLabel : str.basicAuthLabel}'
                    '${s.allowUnsafeSsl ? str.allowUnsafeSslTag : ""}',
                  ),
                  isThreeLine: true,
                  onTap: () async {
                    await ref.read(serversProvider.notifier).setDefault(s.id);
                    if (context.mounted && Navigator.of(context).canPop()) {
                      Navigator.of(context).pop();
                    }
                  },
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) async {
                      if (action == 'default') {
                        await ref.read(serversProvider.notifier).setDefault(s.id);
                      } else if (action == 'edit') {
                        if (context.mounted) _openEditor(context, ref, s);
                      } else if (action == 'delete') {
                        await ref.read(serversProvider.notifier).delete(s.id);
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'default',
                        child: Text(str.setAsDefault),
                      ),
                      PopupMenuItem(value: 'edit', child: Text(str.edit)),
                      PopupMenuItem(value: 'delete', child: Text(str.delete)),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openEditor(context, ref, null),
        icon: const Icon(Icons.add),
        label: Text(str.addServer),
      ),
    );
  }

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref,
    ServerConnection? initial,
  ) async {
    final savedAsDefault = await showDialog<bool>(
      context: context,
      builder: (_) => _ServerEditorDialog(
        initial: initial,
        clientFactory: clientFactory,
      ),
    );
    if (savedAsDefault == true &&
        context.mounted &&
        Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }
}

class _EmptyServersGuide extends StatelessWidget {
  final void Function(StarterServerTemplate tpl) onQuickAdd;
  final VoidCallback onCustomAdd;

  const _EmptyServersGuide({
    required this.onQuickAdd,
    required this.onCustomAdd,
  });

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Icon(Icons.cloud_queue, size: 56, color: Color(0xFF1B365D)),
        const SizedBox(height: 12),
        Text(
          s.welcomeTitle,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          s.welcomeSubtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF475569), height: 1.5),
        ),
        const SizedBox(height: 20),
        for (final tpl in kStarterServerTemplates)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: const Icon(Icons.bolt, color: Color(0xFF2563EB)),
              title: Text(
                tpl.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text('${tpl.baseUrl}\n${tpl.description}'),
              isThreeLine: true,
              trailing: FilledButton(
                onPressed: () => onQuickAdd(tpl),
                child: Text(s.useThisUrl),
              ),
            ),
          ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: onCustomAdd,
          icon: const Icon(Icons.add),
          label: Text(s.addRedmineServer),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const HelpAboutScreen()),
          ),
          icon: const Icon(Icons.help_outline),
          label: Text(s.helpAndApiKeyGuide),
        ),
      ],
    );
  }
}

class _ServerEditorDialog extends ConsumerStatefulWidget {
  final ServerConnection? initial;
  final RedmineApiClient Function(ServerConnection server)? clientFactory;

  const _ServerEditorDialog({this.initial, this.clientFactory});

  @override
  ConsumerState<_ServerEditorDialog> createState() =>
      _ServerEditorDialogState();
}

class _ServerEditorDialogState extends ConsumerState<_ServerEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _apiKeyCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late ServerAuthType _authType;
  late bool _unsafeSsl;
  late bool _isDefault;
  bool _testing = false;
  bool _saving = false;
  String? _testMessage;
  bool _testOk = false;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _nameCtrl = TextEditingController(text: init?.name ?? '');
    _urlCtrl = TextEditingController(text: init?.baseUrl ?? '');
    _apiKeyCtrl = TextEditingController(text: init?.apiKey ?? '');
    _userCtrl = TextEditingController(text: init?.username ?? '');
    _passCtrl = TextEditingController(text: init?.password ?? '');
    _authType = init?.authType ?? ServerAuthType.basic;
    _unsafeSsl = init?.allowUnsafeSsl ?? false;
    _isDefault = init?.isDefault ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _apiKeyCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  String _deriveDefaultName(String rawUrl) {
    final normalized = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (normalized.isEmpty) return 'Redmine';
    for (final tpl in kStarterServerTemplates) {
      if (normalized == tpl.baseUrl.replaceAll(RegExp(r'/+$'), '')) {
        return tpl.name;
      }
    }
    final uri = Uri.tryParse(normalized);
    if (uri != null) {
      final segs = uri.pathSegments.where((s) => s.trim().isNotEmpty).toList();
      if (segs.isNotEmpty) {
        final last = segs.last.trim();
        return last.length <= 8 ? last.toUpperCase() : last;
      }
      if (uri.host.isNotEmpty) return uri.host;
    }
    return 'Redmine';
  }

  ServerConnection _buildModel() {
    final urlText = _urlCtrl.text.trim().replaceAll(RegExp(r'/+$'), '');
    final nameText = _nameCtrl.text.trim();
    return ServerConnection(
      id: widget.initial?.id ?? const Uuid().v4(),
      name: nameText.isEmpty ? _deriveDefaultName(urlText) : nameText,
      baseUrl: urlText,
      authType: _authType,
      apiKey: _apiKeyCtrl.text.trim(),
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
      allowUnsafeSsl: _unsafeSsl,
      isDefault: _isDefault,
      lastProjectId: widget.initial?.lastProjectId,
    );
  }

  Future<void> _test() async {
    final s = AppStrings.of(context);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _testing = true;
      _testMessage = s.testingConnectionMsg;
      _testOk = false;
    });
    try {
      final client = (widget.clientFactory ?? RedmineApiClient.new)(
        _buildModel(),
      );
      final meta = await client.getMetadata(requireAuthenticatedUser: true);
      final user = meta.user?.displayName ?? s.authenticatedFallback;
      if (mounted) {
        setState(() {
          _testOk = true;
          _testMessage = s.connectionSucceededMsg(
            user,
            meta.projects.length,
            meta.customFields.length,
          );
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _testOk = false;
          _testMessage = s.connectionFailedMsg(formatRedmineErrorMessage(e, s));
        });
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _save() async {
    final s = AppStrings.of(context);
    if (!(_formKey.currentState?.validate() ?? false)) {
      setState(() {
        _testOk = false;
        _testMessage = s.fixHighlightedFieldsMsg;
      });
      return;
    }
    setState(() {
      _saving = true;
      _testMessage = null;
    });
    try {
      final model = _buildModel();
      await ref.read(serversProvider.notifier).upsert(model);
      if (mounted) Navigator.of(context).pop(model.isDefault);
    } catch (e) {
      if (mounted) {
        setState(() {
          _testOk = false;
          _testMessage = s.saveFailedMsg('$e');
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return AlertDialog(
      title: Text(
        widget.initial == null ? s.newServerTitle : s.editServerTitle,
      ),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (kStarterServerTemplates.isNotEmpty) ...[
                        Wrap(
                          spacing: 6,
                          children: kStarterServerTemplates
                              .map(
                                (tpl) => ActionChip(
                                  label: Text(tpl.name),
                                  onPressed: () {
                                    setState(() {
                                      _nameCtrl.text = tpl.name;
                                      _urlCtrl.text = tpl.baseUrl;
                                    });
                                  },
                                ),
                              )
                              .toList(),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextFormField(
                        controller: _nameCtrl,
                        decoration: InputDecoration(
                          labelText: s.serverNameLabel,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextFormField(
                        controller: _urlCtrl,
                        decoration: InputDecoration(
                          labelText: s.serverUrlLabel,
                          hintText: 'https://redmine.example.com',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) {
                            return s.enterUrlError;
                          }
                          if (!v.trim().startsWith('http')) {
                            return s.urlSchemeError;
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 10),
                      SegmentedButton<ServerAuthType>(
                        segments: [
                          ButtonSegment(
                            value: ServerAuthType.basic,
                            label: Text(
                              s.authBasic,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ButtonSegment(
                            value: ServerAuthType.apiKey,
                            label: Text(
                              s.authApiKeyRecommended,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                        selected: {_authType},
                        onSelectionChanged: (sel) =>
                            setState(() => _authType = sel.first),
                      ),
                      const SizedBox(height: 10),
                      if (_authType == ServerAuthType.apiKey)
                        TextFormField(
                          controller: _apiKeyCtrl,
                          decoration: InputDecoration(
                            labelText: s.personalApiKeyLabel,
                            hintText: s.personalApiKeyHint,
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? s.enterApiKeyError
                              : null,
                        )
                      else ...[
                        TextFormField(
                          controller: _userCtrl,
                          decoration: InputDecoration(
                            labelText: s.usernameLabel,
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? s.enterUsernameError
                              : null,
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _passCtrl,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: s.passwordLabel,
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          validator: (v) =>
                              (v == null || v.isEmpty) ? s.enterPasswordError : null,
                        ),
                      ],
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.allowUnsafeSslTitle),
                        subtitle: Text(s.allowUnsafeSslSubtitle),
                        value: _unsafeSsl,
                        onChanged: (v) => setState(() => _unsafeSsl = v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.setAsDefaultServerTitle),
                        value: _isDefault,
                        onChanged: (v) => setState(() => _isDefault = v),
                      ),
                    ],
                  ),
                ),
              ),
              if (_testMessage != null) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _testOk
                        ? const Color(0xFFDCFCE7)
                        : const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _testMessage!,
                    style: TextStyle(
                      fontSize: 12,
                      color: _testOk
                          ? const Color(0xFF166534)
                          : const Color(0xFF991B1B),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: (_testing || _saving) ? null : _test,
          child: Text(_testing ? s.testingButton : s.testConnectionButton),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? s.saving : s.save),
        ),
      ],
    );
  }
}
