import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../services/app_update_service.dart';
import '../../services/app_updater/platform_launcher.dart';

const String kAppVersion = '1.0.9';
const String kAppBuildNumber = '10';

class HelpAboutScreen extends StatefulWidget {
  final AppUpdateService? updateService;
  final PlatformLauncher? platformLauncher;

  const HelpAboutScreen({
    super.key,
    this.updateService,
    this.platformLauncher,
  });

  @override
  State<HelpAboutScreen> createState() => _HelpAboutScreenState();
}

class _HelpAboutScreenState extends State<HelpAboutScreen> {
  late final AppUpdateService _updateService;
  late final PlatformLauncher _platformLauncher;
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _updateService = widget.updateService ?? AppUpdateService();
    _platformLauncher = widget.platformLauncher ?? createDefaultPlatformLauncher();
  }

  Future<void> _copyText(String text, String snackMessage) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(snackMessage)));
  }

  Future<void> _openExternalUrl(String url) async {
    final s = AppStrings.of(context);
    final opened = await _platformLauncher.openUrl(url);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(s.openUrlFailedMessage)));
    }
  }

  Future<void> _onCheckForUpdates() async {
    if (_checkingUpdate) return;
    final s = AppStrings.of(context);
    setState(() => _checkingUpdate = true);

    try {
      final result = await _updateService.checkForUpdate(
        currentVersion: kAppVersion,
      );
      if (!mounted) return;
      setState(() => _checkingUpdate = false);

      if (!result.hasUpdate) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(content: Text(s.alreadyLatestVersion(kAppVersion))),
          );
        return;
      }

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _UpdateAvailableDialog(
          result: result,
          updateService: _updateService,
          platformLauncher: _platformLauncher,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _checkingUpdate = false);
      final detail = e.toString();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(s.updateCheckFailedTitle),
          content: Text(s.updateCheckFailedBody(detail)),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _copyText(kGithubReleasesPageUrl, s.updateCopiedLinkMessage);
              },
              child: Text(s.updateCopyLink),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(s.updateLater),
            ),
            FilledButton.tonal(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _openExternalUrl(kGithubReleasesPageUrl);
              },
              child: Text(s.updateOpenInBrowser),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _checkingUpdate = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: Text(s.helpScreenTitle),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          _SectionCard(
            icon: Icons.rocket_launch_outlined,
            title: s.quickGuideTitle,
            titleColor: primary,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _GuideStep(
                  step: '1',
                  title: s.guideStep1Title,
                  detail: s.guideStep1Detail,
                ),
                const SizedBox(height: 10),
                _GuideStep(
                  step: '2',
                  title: s.guideStep2Title,
                  detail: s.guideStep2Detail,
                ),
                const SizedBox(height: 10),
                _GuideStep(
                  step: '3',
                  title: s.guideStep3Title,
                  detail: s.guideStep3Detail,
                ),
                const SizedBox(height: 10),
                _GuideStep(
                  step: '4',
                  title: s.guideStep4Title,
                  detail: s.guideStep4Detail,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _SectionCard(
            icon: Icons.quiz_outlined,
            title: s.faqSectionTitle,
            titleColor: primary,
            child: Column(
              children: [
                _FaqItem(question: s.faqRestApiQ, answer: s.faqRestApiA),
                const Divider(height: 1),
                _FaqItem(question: s.faq1Q, answer: s.faq1A),
                const Divider(height: 1),
                _FaqItem(question: s.faq2Q, answer: s.faq2A),
                const Divider(height: 1),
                _FaqItem(question: s.faq3Q, answer: s.faq3A),
                const Divider(height: 1),
                _FaqItem(question: s.faq4Q, answer: s.faq4A),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _SectionCard(
            icon: Icons.info_outline,
            title: s.developerSectionTitle,
            titleColor: primary,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Container(
                          width: 56,
                          height: 56,
                          color: primary,
                          child: const Icon(
                            Icons.camera_alt_outlined,
                            color: Colors.white,
                            size: 28,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            s.appTitle,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Redmine Field · v$kAppVersion (Build $kAppBuildNumber)',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _InfoRow(s.infoLabelAppName, '${s.appTitle} (Redmine Field)'),
                _InfoRow(
                  s.infoLabelVersion,
                  'v$kAppVersion (Build $kAppBuildNumber)',
                ),
                _InfoRow(s.infoLabelDeveloper, 'wanghui@ctci.com'),
                _LinkInfoRow(
                  label: s.infoLabelGithub,
                  url: kGithubRepoUrl,
                  copyTooltip: s.copyGithubUrlTooltip,
                  onTapUrl: () => _openExternalUrl(kGithubRepoUrl),
                  onCopyUrl: () =>
                      _copyText(kGithubRepoUrl, s.copiedGithubUrlMessage),
                ),
                _InfoRow(
                  s.infoLabelTechStack,
                  'Flutter · Material 3 · SQLite · Redmine REST API',
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.privacyNoticeTitle,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        s.privacyNoticeBody,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: () => showLicensePage(
                          context: context,
                          applicationName: s.appTitle,
                          applicationVersion: 'v$kAppVersion ($kAppBuildNumber)',
                        ),
                        icon: const Icon(Icons.description_outlined, size: 16),
                        label: Text(
                          s.viewOpenSourceLicenses,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (!kIsWeb && !_platformLauncher.isWeb) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            visualDensity: VisualDensity.compact,
                            textStyle: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed:
                              _checkingUpdate ? null : _onCheckForUpdates,
                          icon: _checkingUpdate
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.system_update_outlined,
                                  size: 16,
                                ),
                          label: Text(
                            _checkingUpdate
                                ? s.checkingForUpdates
                                : s.checkForUpdates,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

enum _DialogDownloadStage {
  idle,
  downloading,
  verifying,
  awaitingPermission,
  launchingInstaller,
  failed,
}

class _UpdateAvailableDialog extends StatefulWidget {
  final UpdateCheckResult result;
  final AppUpdateService updateService;
  final PlatformLauncher platformLauncher;

  const _UpdateAvailableDialog({
    required this.result,
    required this.updateService,
    required this.platformLauncher,
  });

  @override
  State<_UpdateAvailableDialog> createState() => _UpdateAvailableDialogState();
}

class _UpdateAvailableDialogState extends State<_UpdateAvailableDialog> {
  late UpdateCheckResult _currentResult;
  _DialogDownloadStage _stage = _DialogDownloadStage.idle;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _activeMirror;
  String? _errorMessage;
  String? _downloadedApkPath;
  CancelToken? _cancelToken;

  @override
  void initState() {
    super.initState();
    _currentResult = widget.result;
  }

  @override
  void dispose() {
    _cancelToken?.cancel('dialog closed');
    super.dispose();
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _startDownload({bool allowMetadataRefresh = true}) async {
    final asset = _currentResult.matchedAndroidAsset;
    if (asset == null) return;
    final s = AppStrings.of(context);
    final token = CancelToken();

    setState(() {
      _stage = _DialogDownloadStage.downloading;
      _receivedBytes = 0;
      _totalBytes = asset.size;
      _activeMirror = null;
      _errorMessage = null;
      _cancelToken = token;
    });

    try {
      final downloadResult = await widget.updateService.downloadAndVerifyApk(
        asset: asset,
        checksumAsset: _currentResult.checksumAsset,
        cancelToken: token,
        onSourceChanged: (mirror) {
          if (!mounted) return;
          setState(() {
            _activeMirror = mirror;
            _receivedBytes = 0;
          });
        },
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _receivedBytes = received;
            if (total > 0) _totalBytes = total;
          });
        },
        onVerifying: () {
          if (!mounted) return;
          setState(() => _stage = _DialogDownloadStage.verifying);
        },
      );

      if (!mounted) return;
      _downloadedApkPath = downloadResult.filePath;
      await _tryInstallDownloadedApk();
    } on DioException catch (e) {
      if (!mounted) return;
      if (CancelToken.isCancel(e)) {
        setState(() {
          _stage = _DialogDownloadStage.idle;
          _errorMessage = s.updateDownloadCancelled;
        });
        return;
      }
      await _handleDownloadError(
        e.message ?? e.toString(),
        allowMetadataRefresh: allowMetadataRefresh,
      );
    } catch (e) {
      if (!mounted) return;
      await _handleDownloadError(
        e.toString(),
        allowMetadataRefresh: allowMetadataRefresh,
      );
    }
  }

  Future<void> _handleDownloadError(
    String message, {
    required bool allowMetadataRefresh,
  }) async {
    if (allowMetadataRefresh) {
      try {
        final refreshed = await widget.updateService.checkForUpdate(
          currentVersion: _currentResult.currentVersion,
          isDebugBuild: _currentResult.isDebugChannel,
        );
        if (!mounted) return;
        if (refreshed.matchedAndroidAsset != null) {
          setState(() => _currentResult = refreshed);
          await _startDownload(allowMetadataRefresh: false);
          return;
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _stage = _DialogDownloadStage.failed;
      _errorMessage = message;
    });
  }

  Future<void> _tryInstallDownloadedApk() async {
    final path = _downloadedApkPath;
    if (path == null) return;
    final s = AppStrings.of(context);

    final canInstall = await widget.platformLauncher.canRequestPackageInstalls();
    if (!mounted) return;
    if (!canInstall) {
      setState(() => _stage = _DialogDownloadStage.awaitingPermission);
      return;
    }

    setState(() => _stage = _DialogDownloadStage.launchingInstaller);
    final launched = await widget.platformLauncher.installApk(path);
    if (!mounted) return;
    if (launched) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        _stage = _DialogDownloadStage.failed;
        _errorMessage = s.updateInstallLaunchFailed;
      });
    }
  }

  Future<void> _openBrowser(String url) async {
    final s = AppStrings.of(context);
    final opened = await widget.platformLauncher.openUrl(url);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.openUrlFailedMessage)),
      );
    }
  }

  Future<void> _copyLink(String url) async {
    final s = AppStrings.of(context);
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s.updateCopiedLinkMessage)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final release = _currentResult.latest;
    final matchedAsset = _currentResult.matchedAndroidAsset;
    final isAndroid = widget.platformLauncher.isAndroid;
    final canDownloadInApp = isAndroid && matchedAsset != null;
    final fallbackLink = matchedAsset?.downloadUrl ?? release.htmlUrl;
    final channelLabel = _currentResult.isDebugChannel
        ? s.updateChannelDebug
        : s.updateChannelRelease;
    final progressValue = _totalBytes > 0
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : null;

    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      title: Text(s.updateAvailableTitle),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  s.updateVersionChange(
                    _currentResult.currentVersion,
                    release.version,
                  ),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                if (isAndroid)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0F2FE),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      channelLabel,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0369A1),
                      ),
                    ),
                  ),
              ],
            ),
            if (isAndroid && matchedAsset != null) ...[
              const SizedBox(height: 6),
              Text(
                s.updatePackageLabel(
                  matchedAsset.name,
                  _formatBytes(matchedAsset.size),
                ),
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF475569),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              s.updateReleaseNotesTitle,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 140),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    release.notes.isNotEmpty
                        ? release.notes
                        : s.updateNoReleaseNotes,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF334155),
                      height: 1.45,
                    ),
                  ),
                ),
              ),
            ),
            if (_currentResult.missingFlavorAsset && isAndroid) ...[
              const SizedBox(height: 10),
              _NoticeBanner(
                color: const Color(0xFFFEF3C7),
                textColor: const Color(0xFF92400E),
                text: s.updateMissingDebugApkNotice,
              ),
            ] else if (widget.platformLauncher.isIOS) ...[
              const SizedBox(height: 10),
              _NoticeBanner(
                color: const Color(0xFFF1F5F9),
                textColor: const Color(0xFF334155),
                text: s.updateIosNotice,
              ),
            ] else if (widget.platformLauncher.isWeb || !isAndroid) ...[
              const SizedBox(height: 10),
              _NoticeBanner(
                color: const Color(0xFFF1F5F9),
                textColor: const Color(0xFF334155),
                text: s.updateWebNotice,
              ),
            ],
            if (_stage == _DialogDownloadStage.downloading) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(value: progressValue),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      _activeMirror == null
                          ? s.updateDownloadingDirect
                          : s.updateDownloadingMirror(_activeMirror!),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _totalBytes > 0
                        ? '${_formatBytes(_receivedBytes)} / ${_formatBytes(_totalBytes)}'
                        : _formatBytes(_receivedBytes),
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
            ] else if (_stage == _DialogDownloadStage.verifying) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(
                s.updateVerifyingApk,
                style: const TextStyle(fontSize: 12, color: Color(0xFF475569)),
              ),
            ] else if (_stage == _DialogDownloadStage.launchingInstaller) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
              const SizedBox(height: 6),
              Text(
                s.updateInstallingApk,
                style: const TextStyle(fontSize: 12, color: Color(0xFF0369A1)),
              ),
            ] else if (_stage == _DialogDownloadStage.awaitingPermission) ...[
              const SizedBox(height: 12),
              _NoticeBanner(
                color: const Color(0xFFE0F2FE),
                textColor: const Color(0xFF0C4A6E),
                text: '${s.updatePermissionTitle}\n${s.updatePermissionBody}',
              ),
            ],
            if (_errorMessage != null &&
                (_stage == _DialogDownloadStage.failed ||
                    _stage == _DialogDownloadStage.idle)) ...[
              const SizedBox(height: 10),
              _NoticeBanner(
                color: const Color(0xFFFEE2E2),
                textColor: const Color(0xFF991B1B),
                text: _stage == _DialogDownloadStage.failed
                    ? s.updateDownloadFailed(_errorMessage!)
                    : _errorMessage!,
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (_stage == _DialogDownloadStage.downloading ||
            _stage == _DialogDownloadStage.verifying) ...[
          TextButton(
            onPressed: () {
              _cancelToken?.cancel('user cancelled');
            },
            child: Text(s.updateCancelDownload),
          ),
        ] else if (_stage == _DialogDownloadStage.awaitingPermission) ...[
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  onPressed: _tryInstallDownloadedApk,
                  child: Text(s.updateContinueInstall),
                ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(s.updateLater),
                    ),
                    OutlinedButton(
                      onPressed: () =>
                          widget.platformLauncher.openInstallPermissionSettings(),
                      child: Text(s.updateOpenPermissionSettings),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ] else ...[
          SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (canDownloadInApp)
                  FilledButton.icon(
                    onPressed: _startDownload,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: Text(s.updateDownloadAndInstall),
                  )
                else
                  FilledButton.icon(
                    onPressed: () => _openBrowser(release.htmlUrl),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(s.updateOpenInBrowser),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(s.updateLater),
                    ),
                    TextButton(
                      onPressed: () => _copyLink(fallbackLink),
                      child: Text(s.updateCopyLink),
                    ),
                    if (canDownloadInApp)
                      OutlinedButton(
                        onPressed: () => _openBrowser(release.htmlUrl),
                        child: Text(s.updateOpenInBrowser),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  final Color color;
  final Color textColor;
  final String text;

  const _NoticeBanner({
    required this.color,
    required this.textColor,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, color: textColor, height: 1.4),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color titleColor;
  final Widget child;

  const _SectionCard({
    required this.icon,
    required this.title,
    required this.titleColor,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 20, color: titleColor),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: titleColor,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 18),
            child,
          ],
        ),
      ),
    );
  }
}

class _GuideStep extends StatelessWidget {
  final String step;
  final String title;
  final String detail;

  const _GuideStep({
    required this.step,
    required this.title,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 11,
          backgroundColor: primary,
          child: Text(
            step,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF475569),
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FaqItem extends StatelessWidget {
  final String question;
  final String answer;

  const _FaqItem({required this.question, required this.answer});

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 10),
      title: Text(
        question,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Color(0xFF1E293B),
        ),
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            answer,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF475569),
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 94,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkInfoRow extends StatelessWidget {
  final String label;
  final String url;
  final String copyTooltip;
  final VoidCallback onTapUrl;
  final VoidCallback onCopyUrl;

  const _LinkInfoRow({
    required this.label,
    required this.url,
    required this.copyTooltip,
    required this.onTapUrl,
    required this.onCopyUrl,
  });

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 94,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            child: InkWell(
              onTap: onTapUrl,
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  url,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: primary,
                    decoration: TextDecoration.underline,
                    decorationColor: primary,
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            onPressed: onCopyUrl,
            tooltip: copyTooltip,
            icon: const Icon(Icons.copy_rounded, size: 17),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          ),
        ],
      ),
    );
  }
}
