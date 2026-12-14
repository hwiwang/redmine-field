import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../data/models/app_settings.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/app_providers.dart';
import 'form_rules_screen.dart';
import 'help_about_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late TextEditingController _wmCustomCtrl;
  late TextEditingController _asrUrlCtrl;
  late TextEditingController _asrModelCtrl;
  late TextEditingController _asrKeyCtrl;

  @override
  void initState() {
    super.initState();
    final s = ref.read(appSettingsProvider);
    _wmCustomCtrl = TextEditingController(text: s.watermarkCustomText);
    _asrUrlCtrl = TextEditingController(text: s.cloudAsrBaseUrl);
    _asrModelCtrl = TextEditingController(text: s.cloudAsrModel);
    _asrKeyCtrl = TextEditingController(text: s.cloudAsrApiKey);
  }

  @override
  void dispose() {
    _wmCustomCtrl.dispose();
    _asrUrlCtrl.dispose();
    _asrModelCtrl.dispose();
    _asrKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveSettings(AppSettings next) async {
    await ref.read(appSettingsProvider.notifier).update(next);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appSettingsProvider);
    final str = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(str.settingsScreenTitle)),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _SectionTitle(str.settingsSecLanguage),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<AppLanguage>(
                    isExpanded: true,
                    initialValue: s.language,
                    decoration: InputDecoration(
                      labelText: str.uiLanguageDropdownLabel,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: AppLanguage.values
                        .map(
                          (opt) => DropdownMenuItem<AppLanguage>(
                            value: opt,
                            child: Text(
                              str.appLanguageLabel(opt),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      _saveSettings(s.copyWith(language: v));
                    },
                  ),
                  const SizedBox(height: 8),
                  Text(
                    str.uiLanguageHint,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SectionTitle(str.settingsSecPhoto),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(str.photoMaxDimDesc),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: [
                        const ButtonSegment(
                          value: 1280,
                          label: Text(
                            '1280px',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                        ButtonSegment(
                          value: 1600,
                          label: Text(
                            str.rec1600Label,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5),
                          ),
                        ),
                        const ButtonSegment(
                          value: 1920,
                          label: Text(
                            '1920px',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ],
                      selected: {s.photoMaxDimension},
                      onSelectionChanged: (v) =>
                          _saveSettings(s.copyWith(photoMaxDimension: v.first)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SectionTitle(str.settingsSecWatermark),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(str.wmDefaultEnableTitle),
                    subtitle: Text(str.wmDefaultEnableSubtitle),
                    value: s.watermarkEnabled,
                    onChanged: (v) =>
                        _saveSettings(s.copyWith(watermarkEnabled: v)),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(str.wmShowTime),
                    value: s.watermarkShowTime,
                    onChanged: (v) =>
                        _saveSettings(s.copyWith(watermarkShowTime: v ?? true)),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(str.wmShowProject),
                    value: s.watermarkShowProject,
                    onChanged: (v) => _saveSettings(
                      s.copyWith(watermarkShowProject: v ?? true),
                    ),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(str.wmShowUnit),
                    value: s.watermarkShowUnit,
                    onChanged: (v) =>
                        _saveSettings(s.copyWith(watermarkShowUnit: v ?? true)),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _wmCustomCtrl,
                    decoration: InputDecoration(
                      labelText: str.wmCustomTextLabel,
                      hintText: str.wmCustomTextHint,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) =>
                        _saveSettings(s.copyWith(watermarkCustomText: v)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SectionTitle(str.settingsSecVoice),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<VoiceInputMode>(
                      segments: [
                        ButtonSegment(
                          value: VoiceInputMode.system,
                          label: Text(
                            str.voiceModeSystemBtn,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                        ButtonSegment(
                          value: VoiceInputMode.cloud,
                          label: Text(
                            str.voiceModeCloudBtn,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                      selected: {s.voiceMode},
                      onSelectionChanged: (v) =>
                          _saveSettings(s.copyWith(voiceMode: v.first)),
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (s.voiceMode == VoiceInputMode.system)
                    Text(
                      str.voiceModeSystemNote,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF475569),
                      ),
                    )
                  else ...[
                    DropdownButtonFormField<CloudAsrProvider>(
                      isExpanded: true,
                      initialValue: s.cloudAsrProvider,
                      decoration: InputDecoration(
                        labelText: str.cloudAsrProviderLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: CloudAsrProvider.whisper,
                          child: Text(
                            str.cloudAsrWhisperLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DropdownMenuItem(
                          value: CloudAsrProvider.gemini,
                          child: Text(
                            str.cloudAsrGeminiLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        if (v == CloudAsrProvider.gemini &&
                            _asrUrlCtrl.text.contains('openai.com')) {
                          _asrUrlCtrl.text =
                              'https://generativelanguage.googleapis.com';
                          _asrModelCtrl.text = 'gemini-2.5-flash';
                        } else if (v == CloudAsrProvider.whisper &&
                            _asrUrlCtrl.text.contains('googleapis.com')) {
                          _asrUrlCtrl.text = 'https://api.openai.com/v1';
                          _asrModelCtrl.text = 'whisper-1';
                        }
                        _saveSettings(
                          s.copyWith(
                            cloudAsrProvider: v,
                            cloudAsrBaseUrl: _asrUrlCtrl.text,
                            cloudAsrModel: _asrModelCtrl.text,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<CloudAsrLanguage>(
                      isExpanded: true,
                      initialValue: s.cloudAsrLanguage,
                      decoration: InputDecoration(
                        labelText: str.cloudAsrLanguageFieldLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: CloudAsrLanguage.values
                          .map(
                            (langOpt) => DropdownMenuItem<CloudAsrLanguage>(
                              value: langOpt,
                              child: Text(
                                str.cloudAsrLanguageLabel(langOpt),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        _saveSettings(s.copyWith(cloudAsrLanguage: v));
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _asrUrlCtrl,
                      decoration: InputDecoration(
                        labelText: str.cloudAsrBaseUrlLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) =>
                          _saveSettings(s.copyWith(cloudAsrBaseUrl: v)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _asrModelCtrl,
                      decoration: InputDecoration(
                        labelText: str.cloudAsrModelLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) =>
                          _saveSettings(s.copyWith(cloudAsrModel: v)),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _asrKeyCtrl,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: str.cloudAsrApiKeyLabel,
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) =>
                          _saveSettings(s.copyWith(cloudAsrApiKey: v)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SectionTitle(str.formRulesSettingsTitle),
          Card(
            child: ListTile(
              leading: const Icon(Icons.alt_route),
              title: Text(str.formRulesScreenTitle),
              subtitle: Text(str.formRulesSettingsSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const FormRulesScreen()),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _SectionTitle(str.settingsSecHelp),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: Text(str.clearLearnedRequiredTitle),
                  subtitle: Text(str.clearLearnedRequiredSubtitle),
                  onTap: () async {
                    await ref
                        .read(appDatabaseProvider)
                        .clearAllLearnedRequiredFields();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(str.clearedLearnedRequiredSnack)),
                      );
                    }
                  },
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.help_outline),
                  title: Text(str.openHelpTileTitle),
                  subtitle: Text(str.helpTileSubtitle(kAppVersion)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const HelpAboutScreen()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w800,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
