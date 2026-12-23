import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../data/models/app_settings.dart';
import '../data/models/redmine_models.dart';
import '../providers/app_providers.dart';

enum ResolvedLanguage { zhHans, zhHant, en }

const List<Locale> kSupportedAppLocales = [
  Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
  Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
  Locale('en'),
];

Locale? localeForAppLanguage(AppLanguage lang) {
  switch (lang) {
    case AppLanguage.system:
      return null;
    case AppLanguage.zhHans:
      return const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
    case AppLanguage.zhHant:
      return const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant');
    case AppLanguage.en:
      return const Locale('en');
  }
}

ResolvedLanguage resolvedLanguageFromLocale(Locale locale) {
  final lang = locale.languageCode.toLowerCase();
  if (lang == 'en') return ResolvedLanguage.en;
  if (lang == 'zh') {
    final script = (locale.scriptCode ?? '').toLowerCase();
    final country = (locale.countryCode ?? '').toUpperCase();
    if (script == 'hant' ||
        country == 'TW' ||
        country == 'HK' ||
        country == 'MO') {
      return ResolvedLanguage.zhHant;
    }
    return ResolvedLanguage.zhHans;
  }
  return ResolvedLanguage.zhHans;
}

Locale resolveAppLocale(
  List<Locale>? deviceLocales,
  Iterable<Locale> supportedLocales,
) {
  if (deviceLocales != null && deviceLocales.isNotEmpty) {
    for (final locale in deviceLocales) {
      final code = locale.languageCode.toLowerCase();
      if (code == 'en') {
        return const Locale('en');
      }
      if (code == 'zh') {
        return resolvedLanguageFromLocale(locale) == ResolvedLanguage.zhHant
            ? const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')
            : const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
      }
    }
  }
  return const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans');
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) {
    final code = locale.languageCode.toLowerCase();
    return code == 'zh' || code == 'en';
  }

  @override
  Future<AppStrings> load(Locale locale) async {
    return AppStrings(resolvedLanguageFromLocale(locale));
  }

  @override
  bool shouldReload(covariant LocalizationsDelegate<AppStrings> old) => false;
}

class AppStrings {
  final ResolvedLanguage lang;

  const AppStrings(this.lang);

  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();

  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = [
    delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  static AppStrings of(BuildContext context) =>
      Localizations.of<AppStrings>(context, AppStrings) ??
      const AppStrings(ResolvedLanguage.zhHans);

  String _t({
    required String zh,
    required String zhHant,
    required String en,
  }) {
    switch (lang) {
      case ResolvedLanguage.zhHans:
        return zh;
      case ResolvedLanguage.zhHant:
        return zhHant;
      case ResolvedLanguage.en:
        return en;
    }
  }

  String joinList(List<String> items) =>
      items.join(lang == ResolvedLanguage.en ? ', ' : '、');

  // === Common ===
  String get appTitle => _t(
        zh: 'Redmine 现场巡检',
        zhHant: 'Redmine 現場巡檢',
        en: 'Redmine Field',
      );
  String get cancel => _t(zh: '取消', zhHant: '取消', en: 'Cancel');
  String get save => _t(zh: '保存', zhHant: '儲存', en: 'Save');
  String get saving => _t(zh: '保存中...', zhHant: '儲存中...', en: 'Saving...');
  String get edit => _t(zh: '编辑', zhHant: '編輯', en: 'Edit');
  String get delete => _t(zh: '删除', zhHant: '刪除', en: 'Delete');
  String get retry => _t(zh: '重试', zhHant: '重試', en: 'Retry');
  String get done => _t(zh: '完成', zhHant: '完成', en: 'Done');
  String get clear => _t(zh: '清空', zhHant: '清空', en: 'Clear');
  String get watermarkLabel => _t(zh: '水印', zhHant: '浮水印', en: 'Watermark');
  String get takePhoto => _t(zh: '直接拍照', zhHant: '直接拍照', en: 'Camera');
  String get pickFromGallery =>
      _t(zh: '相册选图', zhHant: '相簿選圖', en: 'Gallery');
  String get saveToOutboxShort =>
      _t(zh: '存草稿箱', zhHant: '存草稿箱', en: 'Save Draft');
  String get backToEdit =>
      _t(zh: '返回修改', zhHant: '返回修改', en: 'Back to Edit');
  String get continueEditing =>
      _t(zh: '继续编辑', zhHant: '繼續編輯', en: 'Keep Editing');
  String get moveToOutbox =>
      _t(zh: '转存草稿箱', zhHant: '轉存草稿箱', en: 'Save Draft');
  String get searchFilterHint =>
      _t(zh: '输入关键词快速过滤...', zhHant: '輸入關鍵詞快速篩選...', en: 'Filter...');
  String get noMatchingOptions =>
      _t(zh: '无匹配选项', zhHant: '無符合選項', en: 'No matches');
  String get imageLoadFailed =>
      _t(zh: '加载失败', zhHant: '載入失敗', en: 'Failed');
  String get settingsTooltip => _t(zh: '设置', zhHant: '設定', en: 'Settings');
  String get helpTooltip => _t(zh: '使用帮助', zhHant: '使用說明', en: 'Help');
  String get outboxTooltip => _t(zh: '离线草稿箱', zhHant: '離線草稿箱', en: 'Outbox');
  String get languageTooltip =>
      _t(zh: '切换语言', zhHant: '切換語言', en: 'Language');

  // === Language Names ===
  String get langFollowSystem => _t(
        zh: '跟随系统 (System)',
        zhHant: '跟隨系統 (System)',
        en: 'Follow System',
      );
  String get langZhHans => '简体中文';
  String get langZhHant => '繁體中文';
  String get langEn => 'English';

  String appLanguageLabel(AppLanguage option) {
    switch (option) {
      case AppLanguage.system:
        return langFollowSystem;
      case AppLanguage.zhHans:
        return langZhHans;
      case AppLanguage.zhHant:
        return langZhHant;
      case AppLanguage.en:
        return langEn;
    }
  }

  String cloudAsrLanguageLabel(CloudAsrLanguage option) {
    switch (option) {
      case CloudAsrLanguage.zhHans:
        return '简体中文';
      case CloudAsrLanguage.zhHant:
        return '繁體中文';
      case CloudAsrLanguage.en:
        return 'English';
      case CloudAsrLanguage.auto:
        return _t(
          zh: '自动识别 (Auto)',
          zhHant: '自動識別 (Auto)',
          en: 'Auto Detect',
        );
    }
  }

  // === Servers Screen ===
  String get serversScreenTitle => _t(
        zh: 'Redmine 服务器管理',
        zhHant: 'Redmine 伺服器管理',
        en: 'Redmine Servers',
      );
  String get addServer =>
      _t(zh: '新增服务器', zhHant: '新增伺服器', en: 'Add Server');
  String loadFailedPrefix(String err) =>
      _t(zh: '读取失败: $err', zhHant: '讀取失敗: $err', en: 'Load failed: $err');
  String get apiKeyAuthLabel =>
      _t(zh: 'API Key 认证', zhHant: 'API Key 認證', en: 'API Key Auth');
  String get basicAuthLabel =>
      _t(zh: '账号密码 Basic 认证', zhHant: '帳號密碼 Basic 認證', en: 'Basic Auth');
  String get allowUnsafeSslTag => _t(
        zh: ' · 允许自签名证书',
        zhHant: ' · 允許自簽名憑證',
        en: ' · Allow self-signed SSL',
      );
  String get setAsDefault =>
      _t(zh: '设为当前默认', zhHant: '設為目前預設', en: 'Set as Default');
  String get welcomeTitle => _t(
        zh: '欢迎使用 Redmine 现场巡检客户端',
        zhHant: '歡迎使用 Redmine 現場巡檢用戶端',
        en: 'Welcome to Redmine Field',
      );
  String get welcomeSubtitle => _t(
        zh: '请输入您的 Redmine 站点地址（例如 https://redmine.example.com）及个人 API Key 或账号密码即可开始使用',
        zhHant: '請輸入您的 Redmine 站點位址（例如 https://redmine.example.com）及個人 API Key 或帳號密碼即可開始使用',
        en: 'Enter your Redmine URL (e.g. https://redmine.example.com) and API Key or username/password to start.',
      );
  String get useThisUrl =>
      _t(zh: '使用此地址', zhHant: '使用此位址', en: 'Use URL');
  String get addRedmineServer =>
      _t(zh: '添加 Redmine 服务器', zhHant: '新增 Redmine 伺服器', en: 'Add Redmine Server');
  String get helpAndApiKeyGuide => _t(
        zh: '使用帮助与 API Key 获取说明',
        zhHant: '使用說明與 API Key 取得方式',
        en: 'Help & API Key Guide',
      );
  String get newServerTitle =>
      _t(zh: '新增 Redmine 服务器', zhHant: '新增 Redmine 伺服器', en: 'New Redmine Server');
  String get editServerTitle =>
      _t(zh: '编辑服务器', zhHant: '編輯伺服器', en: 'Edit Server');
  String get serverNameLabel => _t(
        zh: '显示名称（留空自动生成）',
        zhHant: '顯示名稱（留空自動產生）',
        en: 'Display Name (optional)',
      );
  String get serverUrlLabel => _t(
        zh: 'Redmine 地址 (URL)',
        zhHant: 'Redmine 位址 (URL)',
        en: 'Redmine URL',
      );
  String get enterUrlError =>
      _t(zh: '请输入地址', zhHant: '請輸入位址', en: 'Enter URL');
  String get urlSchemeError => _t(
        zh: '需以 http:// 或 https:// 开头',
        zhHant: '需以 http:// 或 https:// 開頭',
        en: 'Must start with http:// or https://',
      );
  String get authApiKeyRecommended => _t(
        zh: 'API Key',
        zhHant: 'API Key',
        en: 'API Key',
      );
  String get authBasic =>
      _t(zh: '账号密码', zhHant: '帳號密碼', en: 'Password');
  String get personalApiKeyLabel =>
      _t(zh: '个人 API Key', zhHant: '個人 API Key', en: 'Personal API Key');
  String get personalApiKeyHint => _t(
        zh: '在 Redmine「我的账号」右侧查看',
        zhHant: '在 Redmine「我的帳號」右側查看',
        en: 'Found in Redmine My Account',
      );
  String get enterApiKeyError => _t(
        zh: '请输入 API Key',
        zhHant: '請輸入 API Key',
        en: 'Enter API Key',
      );
  String get usernameLabel =>
      _t(zh: '用户名', zhHant: '使用者名稱', en: 'Username');
  String get enterUsernameError => _t(
        zh: '请输入用户名',
        zhHant: '請輸入使用者名稱',
        en: 'Enter username',
      );
  String get passwordLabel => _t(zh: '密码', zhHant: '密碼', en: 'Password');
  String get enterPasswordError =>
      _t(zh: '请输入密码', zhHant: '請輸入密碼', en: 'Enter password');
  String get allowUnsafeSslTitle => _t(
        zh: '允许自签名 HTTPS 证书',
        zhHant: '允許自簽名 HTTPS 憑證',
        en: 'Allow Self-Signed HTTPS',
      );
  String get allowUnsafeSslSubtitle => _t(
        zh: '内网/私有证书站点可开启',
        zhHant: '內網/私有憑證站點可開啟',
        en: 'Enable for internal/private certs',
      );
  String get setAsDefaultServerTitle => _t(
        zh: '设为默认服务器',
        zhHant: '設為預設伺服器',
        en: 'Set as Default Server',
      );
  String get testingConnectionMsg => _t(
        zh: '正在连接并拉取项目/自定义字段...',
        zhHant: '正在連線並載入專案/自訂欄位...',
        en: 'Connecting and fetching metadata...',
      );
  String get authenticatedFallback =>
      _t(zh: '已认证', zhHant: '已驗證', en: 'Authenticated');
  String connectionSucceededMsg(String user, int projects, int cfs) => _t(
        zh: '连接成功！当前用户：$user · $projects 个项目 · $cfs 个自定义字段',
        zhHant: '連線成功！目前使用者：$user · $projects 個專案 · $cfs 個自訂欄位',
        en: 'Connected! User: $user · $projects projects · $cfs custom fields',
      );
  String connectionFailedMsg(String err) =>
      _t(zh: '连接失败：$err', zhHant: '連線失敗：$err', en: 'Connection failed: $err');
  String get fixHighlightedFieldsMsg => _t(
        zh: '请先完善标红的必填项（Redmine 地址与认证信息）',
        zhHant: '請先填寫標紅的必填項（Redmine 位址與認證資訊）',
        en: 'Complete highlighted required fields first',
      );
  String saveFailedMsg(String err) =>
      _t(zh: '保存失败：$err', zhHant: '儲存失敗：$err', en: 'Save failed: $err');
  String get testingButton =>
      _t(zh: '测试中...', zhHant: '測試中...', en: 'Testing...');
  String get testConnectionButton =>
      _t(zh: '测试连接', zhHant: '測試連線', en: 'Test');

  // === Issue List Screen ===
  String get offlineBannerMsg => _t(
        zh: '当前处于离线缓存视图，仍可点击右下角「+ 拍照录问题」保存草稿箱',
        zhHant: '目前處於離線快取檢視，仍可點擊右下角「+ 拍照錄問題」儲存草稿箱',
        en: 'Offline cached view. Tap "+ Report Issue" to save drafts.',
      );
  String metadataLoadError(String err) => _t(
        zh: '无法加载服务器元数据：$err',
        zhHant: '無法載入伺服器中繼資料：$err',
        en: 'Failed to load server metadata: $err',
      );
  String get retryConnection =>
      _t(zh: '重试连接', zhHant: '重試連線', en: 'Retry');
  String get checkServerConfig =>
      _t(zh: '检查服务器配置', zhHant: '檢查伺服器設定', en: 'Servers');
  String get fabReportIssue =>
      _t(zh: '拍照录问题', zhHant: '拍照錄問題', en: 'Report Issue');
  String get projectLabel => _t(zh: '项目', zhHant: '專案', en: 'Project');
  String get allProjects =>
      _t(zh: '全部项目', zhHant: '全部專案', en: 'All Projects');
  String get statusLabel => _t(zh: '状态', zhHant: '狀態', en: 'Status');
  String get statusOpen => _t(zh: '未关闭', zhHant: '未關閉', en: 'Open');
  String get statusAll => _t(zh: '全部', zhHant: '全部', en: 'All');
  String get statusClosed => _t(zh: '已关闭', zhHant: '已關閉', en: 'Closed');
  String get collapseFiltersTooltip =>
      _t(zh: '收起高级筛选', zhHant: '收起進階篩選', en: 'Hide Filters');
  String get expandFiltersTooltip =>
      _t(zh: '展开自定义字段筛选', zhHant: '展開自訂欄位篩選', en: 'More Filters');
  String get searchHint => _t(
        zh: '搜索 #ID / 主题 / 单元号',
        zhHant: '搜尋 #ID / 主題 / 單元號',
        en: 'Search #ID / subject / field',
      );
  String get applyFilterButton => _t(zh: '筛选', zhHant: '篩選', en: 'Filter');
  String filterByCfTitle(String name) =>
      _t(zh: '按 $name 筛选', zhHant: '依 $name 篩選', en: 'Filter: $name');
  String issuesLoadFailed(String err) =>
      _t(zh: '加载失败: $err', zhHant: '載入失敗: $err', en: 'Failed: $err');
  String get projectNotFoundFallbackMsg => _t(
        zh: '当前项目无法访问或未开启问题模块，已自动切换为“全部项目”',
        zhHant: '目前專案無法存取或未開啟議題模組，已自動切換為「全部專案」',
        en: 'Selected project is unavailable or has issue tracking disabled; switched to All Projects.',
      );
  String get emptyIssuesMsg => _t(
        zh: '当前筛选条件下暂无问题记录\n点击右下角「拍照录问题」可现场新增',
        zhHant: '目前篩選條件下暫無問題紀錄\n點擊右下角「拍照錄問題」可現場新增',
        en: 'No issues match the current filter.\nTap "Report Issue" to add one.',
      );
  String get loadingMore =>
      _t(zh: '加载中...', zhHant: '載入中...', en: 'Loading...');
  String loadMoreCount(int loaded, int total) => _t(
        zh: '加载更多 ($loaded/$total)',
        zhHant: '載入更多 ($loaded/$total)',
        en: 'Load More ($loaded/$total)',
      );
  String get quickCloseAction =>
      _t(zh: '拍照闭环', zhHant: '拍照閉環', en: 'Close');
  String get tagHasAsFound =>
      _t(zh: '含缺失图', zhHant: '含缺失圖', en: 'As-found');
  String get tagHasClosed =>
      _t(zh: '含闭环图', zhHant: '含閉環圖', en: 'Closed');
  String get tagHasAttachments =>
      _t(zh: '含附件图', zhHant: '含附件圖', en: 'Photos');

  // === Create Issue Screen ===
  String get createIssueTitle => _t(
        zh: '现场发现问题录入',
        zhHant: '現場發現問題錄入',
        en: 'Report Field Issue',
      );
  String get step1CaptureTitle => _t(
        zh: '1. 现场缺失拍照 (As-found picture)',
        zhHant: '1. 現場缺失拍照 (As-found picture)',
        en: '1. As-Found Photos',
      );
  String photoPickError(String err) =>
      _t(zh: '获取照片失败: $err', zhHant: '取得照片失敗: $err', en: 'Photo error: $err');
  String get asFoundMainPhotoTitle =>
      _t(zh: 'As-found 主图', zhHant: 'As-found 主圖', en: 'Primary Photo');
  String extraPhotoTitle(int num) =>
      _t(zh: '附加图片 $num', zhHant: '附加圖片 $num', en: 'Extra Photo $num');
  String get mainPhotoBadge =>
      _t(zh: '主图 · 点击标注', zhHant: '主圖 · 點擊標註', en: 'Primary · Annotate');
  String get extraPhotoBadge =>
      _t(zh: '附件 · 点击标注', zhHant: '附件 · 點擊標註', en: 'Extra · Annotate');
  String get bindFirstPhotoToCfLabel => _t(
        zh: '第 1 张照片绑定到自定义字段',
        zhHant: '第 1 張照片綁定到自訂欄位',
        en: 'Bind 1st photo to custom field',
      );
  String get uploadAsRegularAttachment => _t(
        zh: '仅作为普通附件上传',
        zhHant: '僅作為一般附件上傳',
        en: 'Standard attachment only',
      );
  String get noAttachmentCfHint => _t(
        zh: '当前项目未启用图片自定义字段，照片将作为问题「普通附件」上传',
        zhHant: '目前專案未啟用圖片自訂欄位，照片將作為問題「一般附件」上傳',
        en: 'No image custom field configured; photos upload as standard attachments.',
      );
  String get step2DescTitle => _t(
        zh: '2. 问题描述与整改方案',
        zhHant: '2. 問題描述與整改方案',
        en: '2. Subject & Description',
      );
  String get step2DescSubtitle => _t(
        zh: '点击输入框右侧麦克风可语音转文字录入',
        zhHant: '點擊輸入框右側麥克風可語音轉文字錄入',
        en: 'Tap the mic icon on the right for voice input',
      );
  String get subjectFieldLabel =>
      _t(zh: '问题主题 *', zhHant: '問題主題 *', en: 'Subject *');
  String get subjectFieldHint => _t(
        zh: '例如：配电室双门未安装门禁设备',
        zhHant: '例如：配電室雙門未安裝門禁設備',
        en: 'e.g. Missing access control on MCC door',
      );
  String get subjectRequiredError => _t(
        zh: '请输入或语音录入问题描述',
        zhHant: '請輸入或語音錄入問題描述',
        en: 'Please enter or dictate subject',
      );
  String descFieldLabel({required bool required}) {
    if (required) {
      return _t(
        zh: '整改方案 / 详细说明 *',
        zhHant: '整改方案 / 詳細說明 *',
        en: 'Action / Description *',
      );
    }
    return _t(
      zh: '整改方案 / 详细说明（可选）',
      zhHant: '整改方案 / 詳細說明（選填）',
      en: 'Action / Description (optional)',
    );
  }

  String get descFieldHint => _t(
        zh: '例如：增设门禁装置',
        zhHant: '例如：增設門禁裝置',
        en: 'e.g. Install door access controller',
      );
  String get step3ClassifyTitle => _t(
        zh: '3. 问题分类与工程属性',
        zhHant: '3. 問題分類與工程屬性',
        en: '3. Classification & Fields',
      );
  String get step3ClassifySubtitle => _t(
        zh: '已自动记忆各项目上次选择',
        zhHant: '已自動記憶各專案上次選擇',
        en: 'Last choices are remembered per project',
      );
  String get projectFieldLabel =>
      _t(zh: '项目 / Project *', zhHant: '專案 / Project *', en: 'Project *');
  String get trackerFieldLabel =>
      _t(zh: '类型 / Tracker *', zhHant: '類型 / Tracker *', en: 'Tracker *');
  String get priorityFieldLabel =>
      _t(zh: '等级 / Priority *', zhHant: '等級 / Priority *', en: 'Priority *');
  String get step4AssignTitle => _t(
        zh: '4. 指派工程师与计划完成日期',
        zhHant: '4. 指派工程師與計畫完成日期',
        en: '4. Assignee & Due Date',
      );
  String get step4AssignSubtitle => _t(
        zh: '可选 · 自动加载当前项目成员',
        zhHant: '選填 · 自動載入目前專案成員',
        en: 'Optional · Auto-loaded from project members',
      );
  String daysQuickChip(int days) =>
      _t(zh: '+$days天', zhHant: '+$days天', en: '+${days}d');
  String get noAssigneesFoundMsg => _t(
        zh: '未获取到当前项目成员（请检查网络或项目成员配置）',
        zhHant: '未取得到目前專案成員（請檢查網路或專案成員設定）',
        en: 'No project members loaded (check network/permissions)',
      );
  String get selectAssigneeTitle =>
      _t(zh: '选择指派工程师', zhHant: '選擇指派工程師', en: 'Select Assignee');
  String get clearAssigneeTooltip =>
      _t(zh: '清除指派', zhHant: '清除指派', en: 'Clear assignee');
  String assigneeLabel({required bool required}) => _t(
        zh: required ? '指派给 / 责任工程师 *' : '指派给 / 责任工程师',
        zhHant: required ? '指派給 / 責任工程師 *' : '指派給 / 責任工程師',
        en: required ? 'Assignee *' : 'Assignee',
      );
  String get loadingAssigneesHint => _t(
        zh: '正在加载项目成员...',
        zhHant: '正在載入專案成員...',
        en: 'Loading members...',
      );
  String get tapToPickAssigneeEmpty => _t(
        zh: '点击选择指派工程师（可选）',
        zhHant: '點擊選擇指派工程師（選填）',
        en: 'Tap to select assignee (optional)',
      );
  String tapToPickAssigneeCount(int count) => _t(
        zh: '点击选择指派工程师（共 $count 人）',
        zhHant: '點擊選擇指派工程師（共 $count 人）',
        en: 'Tap to select assignee ($count)',
      );
  String dueDateLabel({required bool required}) => _t(
        zh: required ? '计划完成日期 / Due Date *' : '计划完成日期 / Due Date',
        zhHant: required ? '計畫完成日期 / Due Date *' : '計畫完成日期 / Due Date',
        en: required ? 'Due Date *' : 'Due Date',
      );
  String get clearDateTooltip =>
      _t(zh: '清除日期', zhHant: '清除日期', en: 'Clear date');
  String get tapToPickDueDateHint => _t(
        zh: '点击选择计划完成日期（可选）',
        zhHant: '點擊選擇計畫完成日期（選填）',
        en: 'Tap to select due date (optional)',
      );
  String pleaseSelectField(String fieldName) =>
      _t(zh: '请选择 $fieldName', zhHant: '請選擇 $fieldName', en: 'Please select $fieldName');
  String pleaseEnterField(String fieldName) =>
      _t(zh: '请填写 $fieldName', zhHant: '請填寫 $fieldName', en: 'Please enter $fieldName');
  String pleaseAddPhotoForField(String fieldName) => _t(
        zh: '请先拍摄或选择照片（$fieldName 为必填项）',
        zhHant: '請先拍攝或選擇照片（$fieldName 為必填項）',
        en: 'Please capture or select a photo ($fieldName is required)',
      );
  String missingRequiredSummary(List<String> names) => _t(
        zh: '请先完善以下必填项：${joinList(names)}',
        zhHant: '請先完善以下必填項：${joinList(names)}',
        en: 'Missing required fields: ${joinList(names)}',
      );
  String get draftIncompleteDialogTitle => _t(
        zh: '存在未填的必填项',
        zhHant: '存在未填的必填項',
        en: 'Missing Required Fields',
      );
  String draftIncompleteDialogBody(List<String> names) => _t(
        zh: '以下必填字段尚未填写：\n• ${names.join('\n• ')}\n\n存入草稿箱后可在联网时继续补齐，直接同步可能会被 Redmine 拒绝。是否仍要暂存草稿？',
        zhHant: '以下必填欄位尚未填寫：\n• ${names.join('\n• ')}\n\n存入草稿箱後可在連線時繼續補齊，直接同步可能會被 Redmine 拒絕。是否仍要暫存草稿？',
        en: 'These required fields are empty:\n• ${names.join('\n• ')}\n\nSyncing later may fail until completed. Save draft anyway?',
      );
  String get backToCompleteButton =>
      _t(zh: '返回补充', zhHant: '返回補充', en: 'Go Back');
  String get saveDraftAnywayButton =>
      _t(zh: '仍要暂存', zhHant: '仍要暫存', en: 'Save Anyway');
  String untitledDraftSummary(int photoCount) => _t(
        zh: '现场未命名草稿 ($photoCount张图)',
        zhHant: '現場未命名草稿 ($photoCount張圖)',
        en: 'Untitled draft ($photoCount photos)',
      );
  String get savedToOutboxSnack => _t(
        zh: '已保存到离线草稿箱，恢复网络后可一键同步',
        zhHant: '已儲存到離線草稿箱，恢復網路後可一鍵同步',
        en: 'Saved to Outbox for syncing later',
      );
  String get submitNowButton =>
      _t(zh: '提交到 Redmine', zhHant: '提交到 Redmine', en: 'Submit');
  String get preparingSubmit =>
      _t(zh: '准备提交...', zhHant: '準備提交...', en: 'Preparing...');
  String uploadingPhotoProgress(int current, int total) => _t(
        zh: '正在上传照片 ($current/$total)...',
        zhHant: '正在上傳照片 ($current/$total)...',
        en: 'Uploading photo ($current/$total)...',
      );
  String get creatingIssueProgress => _t(
        zh: '正在创建 Redmine 问题...',
        zhHant: '正在建立 Redmine 問題...',
        en: 'Creating Redmine issue...',
      );
  String createdIssueSnack(int id, String subject) => _t(
        zh: '已成功创建 #$id ($subject)',
        zhHant: '已成功建立 #$id ($subject)',
        en: 'Created #$id ($subject)',
      );
  String get validationFailedDialogTitle => _t(
        zh: '表单校验未通过',
        zhHant: '表單驗證未通過',
        en: 'Validation Failed',
      );
  String validationFailedDialogBody(List<String> errors, {bool learned = false}) {
    final bullets = errors.map((e) => '• $e').join('\n');
    final learnedNote = learned
        ? _t(
            zh: '\n\n已自动记住缺失的必填字段标记（*），请补充后重新提交。',
            zhHant: '\n\n已自動記住缺失的必填欄位標記（*），請補充後重新提交。',
            en: '\n\nMissing required fields have been marked (*). Please complete them and try again.',
          )
        : '';
    return _t(
      zh: 'Redmine 拒绝了本次提交：\n$bullets$learnedNote',
      zhHant: 'Redmine 拒絕了本次提交：\n$bullets$learnedNote',
      en: 'Redmine rejected this submission:\n$bullets$learnedNote',
    );
  }

  String get submitFailedNetworkTitle => _t(
        zh: '提交失败 / 信号较弱',
        zhHant: '提交失敗 / 訊號較弱',
        en: 'Submission Failed',
      );
  String submitFailedNetworkBody(String err) => _t(
        zh: '无法连接到 Redmine（$err）。\n是否立即保存到离线草稿箱，以免丢失现场照片与语音内容？',
        zhHant: '無法連線到 Redmine（$err）。\n是否立即儲存到離線草稿箱，以免遺失現場照片與語音內容？',
        en: 'Failed to reach Redmine ($err).\nSave to Outbox so photos and notes are not lost?',
      );

  // === Error Formatting ===
  String get errUnauthorized => _t(
        zh: '认证失败（HTTP 401）：请检查 API Key 或账号密码是否正确',
        zhHant: '認證失敗（HTTP 401）：請檢查 API Key 或帳號密碼是否正確',
        en: 'Authentication failed (HTTP 401): Check API Key or credentials.',
      );
  String get errForbidden => _t(
        zh: '权限不足（HTTP 403）：当前账号无权执行此操作',
        zhHant: '權限不足（HTTP 403）：目前帳號無權執行此操作',
        en: 'Permission denied (HTTP 403): Insufficient permissions.',
      );
  String get errNotFound => _t(
        zh: '目标不存在或 URL 有误（HTTP 404）',
        zhHant: '目標不存在或 URL 有誤（HTTP 404）',
        en: 'Resource not found (HTTP 404).',
      );
  String get errTimeout => _t(
        zh: '网络请求超时，请检查当前信号或服务器响应速度',
        zhHant: '網路請求逾時，請檢查目前訊號或伺服器回應速度',
        en: 'Network request timed out.',
      );
  String get errConnection => _t(
        zh: '网络连接异常，无法到达 Redmine 服务器',
        zhHant: '網路連線異常，無法到達 Redmine 伺服器',
        en: 'Network connection error. Could not reach server.',
      );
  String errServerStatus(int code) => _t(
        zh: '服务器返回异常状态（HTTP $code）',
        zhHant: '伺服器回傳異常狀態（HTTP $code）',
        en: 'Server error (HTTP $code).',
      );
  String get errAuthAnonymousFallback => _t(
        zh: '服务器可访问，但当前账号认证未生效（处于匿名访问状态）。即使使用账号密码登录，也请在 Redmine 后台勾选「启用 REST web service」（Redmine 7.0：管理 → 配置 → 集成；旧版：管理 → 配置 → API），并核对账号密码或 API Key。',
        zhHant: '伺服器可連線，但目前帳號認證未生效（處於匿名存取狀態）。即使使用帳號密碼登入，也請在 Redmine 後台勾選「啟用 REST web service」（Redmine 7.0：管理 → 設定 → 整合；舊版：管理 → 設定 → API），並核對帳號密碼或 API Key。',
        en: 'Server is reachable, but authentication did not take effect (anonymous access). Even with username/password login, enable "Enable REST web service" in Redmine (7.0: Administration → Settings → Integrations; older: Administration → Settings → API) and verify your credentials.',
      );
  String get errAuthRestApiForbidden => _t(
        zh: '服务器拒绝了 REST API 请求（HTTP 403）。即使使用账号密码登录，也请确认 Redmine 后台已勾选「启用 REST web service」（Redmine 7.0：管理 → 配置 → 集成；旧版：管理 → 配置 → API），并检查账号权限。',
        zhHant: '伺服器拒絕了 REST API 請求（HTTP 403）。即使使用帳號密碼登入，也請確認 Redmine 後台已勾選「啟用 REST web service」（Redmine 7.0：管理 → 設定 → 整合；舊版：管理 → 設定 → API），並檢查帳號權限。',
        en: 'Server rejected the REST API request (HTTP 403). Even with username/password login, ensure "Enable REST web service" is enabled in Redmine (7.0: Administration → Settings → Integrations; older: Administration → Settings → API) and check account permissions.',
      );
  String get errAuthRestApiUnauthorized => _t(
        zh: '认证失败（HTTP 401）：请核对账号密码或 API Key，并确认 Redmine 后台已勾选「启用 REST web service」（Redmine 7.0：管理 → 配置 → 集成；旧版：管理 → 配置 → API）。',
        zhHant: '認證失敗（HTTP 401）：請核對帳號密碼或 API Key，並確認 Redmine 後台已勾選「啟用 REST web service」（Redmine 7.0：管理 → 設定 → 整合；舊版：管理 → 設定 → API）。',
        en: 'Authentication failed (HTTP 401): check your username/password or API Key, and ensure "Enable REST web service" is enabled in Redmine (7.0: Administration → Settings → Integrations; older: Administration → Settings → API).',
      );

  // === Issue Detail Screen & Journal Formatter ===
  String issueDetailTitle(int id) =>
      _t(zh: '#$id 详情', zhHant: '#$id 詳情', en: 'Issue #$id');
  String get descSectionTitle =>
      _t(zh: '整改方案 / 描述：', zhHant: '整改方案 / 描述：', en: 'Description:');
  String get attributesSectionTitle =>
      _t(zh: '属性与自定义字段', zhHant: '屬性與自訂欄位', en: 'Fields & Custom Attributes');
  String get attrAuthor => _t(zh: '提出人', zhHant: '提出人', en: 'Author');
  String get attrAssignee => _t(zh: '责任人', zhHant: '責任人', en: 'Assignee');
  String get attrStartDate =>
      _t(zh: '检查日期', zhHant: '檢查日期', en: 'Start Date');
  String get attrDueDate =>
      _t(zh: '计划完成', zhHant: '計畫完成', en: 'Due Date');
  String get photoCompareTitle => _t(
        zh: '整改前后照片对比',
        zhHant: '整改前後照片對比',
        en: 'As-Found vs. Closed Photos',
      );
  String get asFoundFallbackTitle =>
      _t(zh: '缺失照片 (As-found)', zhHant: '缺失照片 (As-found)', en: 'As-found Photo');
  String get closedFallbackTitle =>
      _t(zh: '整改完成图 (Closed)', zhHant: '整改完成圖 (Closed)', en: 'Closed Photo');
  String get noPhotoPlaceholder =>
      _t(zh: '暂无照片', zhHant: '暫無照片', en: 'No photo');
  String otherAttachmentsTitle(int count) => _t(
        zh: '其他附件图片 ($count)',
        zhHant: '其他附件圖片 ($count)',
        en: 'Other Photos ($count)',
      );
  String get closeIssueBottomButton => _t(
        zh: '拍照闭环（上传 Closed picture）',
        zhHant: '拍照閉環（上傳 Closed picture）',
        en: 'Close Issue (Upload Photo)',
      );
  String get journalsSectionTitle =>
      _t(zh: '处理记录 / Journals', zhHant: '處理紀錄 / Journals', en: 'Journals');
  String journalCount(int count) =>
      _t(zh: '$count 条', zhHant: '$count 條', en: '$count');
  String get journalTabAll =>
      _t(zh: '历史记录', zhHant: '歷史紀錄', en: 'History');
  String get journalTabNotes => _t(zh: '说明', zhHant: '說明', en: 'Notes');
  String get journalTabChanges =>
      _t(zh: '更改属性', zhHant: '變更屬性', en: 'Changes');
  String get noJournalsInFilter =>
      _t(zh: '当前筛选下暂无记录', zhHant: '目前篩選下暫無紀錄', en: 'No matching entries');
  String get journalUpdatedByPrefix =>
      _t(zh: '由 ', zhHant: '由 ', en: 'Updated by ');
  String get journalUpdatedAtMid =>
      _t(zh: ' 更新于 ', zhHant: ' 更新於 ', en: ' at ');
  String get journalChangedFromMid =>
      _t(zh: ' 从 ', zhHant: ' 從 ', en: ' changed from ');
  String get journalChangedToMid =>
      _t(zh: ' 变更为 ', zhHant: ' 變更為 ', en: ' to ');

  String get journalFileLabel => _t(zh: '文件', zhHant: '檔案', en: 'File');
  String get journalAddedVerb => _t(zh: '已添加', zhHant: '已新增', en: 'added');
  String get journalDeletedVerb => _t(zh: '已删除', zhHant: '已刪除', en: 'deleted');
  String get journalUpdatedVerb => _t(zh: '已更新', zhHant: '已更新', en: 'updated');
  String get journalSetToVerb => _t(zh: '被设置为', zhHant: '被設為', en: 'set to');
  String get journalChangedVerb => _t(zh: '变更', zhHant: '變更', en: 'changed');
  String journalDeletedWithOld(String oldDisplay) => _t(
        zh: '已删除 (原值: $oldDisplay)',
        zhHant: '已刪除 (原值: $oldDisplay)',
        en: 'deleted (was $oldDisplay)',
      );
  String journalCustomFieldFallback(String name) => _t(
        zh: '自定义字段 #$name',
        zhHant: '自訂欄位 #$name',
        en: 'Custom field #$name',
      );
  String get journalAttrStatus => _t(zh: '状态', zhHant: '狀態', en: 'Status');
  String get journalAttrPriority =>
      _t(zh: '优先级', zhHant: '優先級', en: 'Priority');
  String get journalAttrTracker =>
      _t(zh: '跟踪', zhHant: '追蹤', en: 'Tracker');
  String get journalAttrProject =>
      _t(zh: '项目', zhHant: '專案', en: 'Project');
  String get journalAttrAssignee =>
      _t(zh: '指派给', zhHant: '指派給', en: 'Assignee');
  String get journalAttrDueDate =>
      _t(zh: '计划完成日期', zhHant: '計畫完成日期', en: 'Due date');
  String get journalAttrStartDate =>
      _t(zh: '开始日期', zhHant: '開始日期', en: 'Start date');
  String get journalAttrDoneRatio =>
      _t(zh: '完成度', zhHant: '完成度', en: 'Done %');
  String get journalAttrSubject => _t(zh: '主题', zhHant: '主題', en: 'Subject');
  String get journalAttrDescription =>
      _t(zh: '描述', zhHant: '描述', en: 'Description');
  String get journalAttrCategory =>
      _t(zh: '类别', zhHant: '類別', en: 'Category');
  String get journalAttrVersion =>
      _t(zh: '目标版本', zhHant: '目標版本', en: 'Target version');
  String get journalAttrEstimatedHours =>
      _t(zh: '预期时间', zhHant: '預期工時', en: 'Estimated time');
  String get journalAttrParent =>
      _t(zh: '父任务', zhHant: '父任務', en: 'Parent task');
  String get journalAttrPrivate => _t(zh: '私有', zhHant: '私人', en: 'Private');
  String get journalAttrFallback => _t(zh: '属性', zhHant: '屬性', en: 'Property');
  String hoursUnit(String raw) =>
      _t(zh: '$raw 小时', zhHant: '$raw 小時', en: '$raw h');
  String get boolYes => _t(zh: '是', zhHant: '是', en: 'Yes');
  String get boolNo => _t(zh: '否', zhHant: '否', en: 'No');

  // === Close Issue Sheet ===
  String closeIssueTitle(int id) =>
      _t(zh: '拍照闭环 #$id', zhHant: '拍照閉環 #$id', en: 'Close Issue #$id');
  String currentStatusSubtitle(String proj, String status) => _t(
        zh: '$proj · 当前状态: $status',
        zhHant: '$proj · 目前狀態: $status',
        en: '$proj · Status: $status',
      );
  String get step1ClosedPhotoTitle => _t(
        zh: '1. 整改完成照片 (Closed picture)',
        zhHant: '1. 整改完成照片 (Closed picture)',
        en: '1. Closed Photos',
      );
  String get closedMainPhotoBadge =>
      _t(zh: '闭环主图 · 标注', zhHant: '閉環主圖 · 標註', en: 'Closed · Annotate');
  String get extraPhotoAnnotateBadge =>
      _t(zh: '附件 · 标注', zhHant: '附件 · 標註', en: 'Extra · Annotate');
  String get bindFirstPhotoToClosedCfLabel => _t(
        zh: '第 1 张照片绑定到闭环字段',
        zhHant: '第 1 張照片綁定到閉環欄位',
        en: 'Bind 1st photo to Closed field',
      );
  String get step2TargetStatusLabel => _t(
        zh: '2. 更新问题状态（默认待验证 Completed）',
        zhHant: '2. 更新問題狀態（預設待驗證 Completed）',
        en: '2. Target Status (Default: Completed)',
      );
  String keepCurrentStatusSuffix(String name) => _t(
        zh: '$name (保持原状态)',
        zhHant: '$name (保持原狀態)',
        en: '$name (Keep current)',
      );
  String get step3CloseNotesLabel => _t(
        zh: '3. 闭环说明 / 备注（支持语音录入）',
        zhHant: '3. 閉環說明 / 備註（支援語音錄入）',
        en: '3. Closure Notes (Voice supported)',
      );
  String get closeNotesHint => _t(
        zh: '例如：门禁装置已安装调试完成，请复查',
        zhHant: '例如：門禁裝置已安裝除錯完成，請複查',
        en: 'e.g. Installed and tested, ready for inspection',
      );
  String get closeRequirePhotoOrNotesMsg => _t(
        zh: '请至少拍摄 1 张整改完成照片或填写闭环说明',
        zhHant: '請至少拍攝 1 張整改完成照片或填寫閉環說明',
        en: 'Add at least 1 closed photo or enter notes',
      );
  String get updatingIssueProgress => _t(
        zh: '正在更新 Redmine 状态与闭环字段...',
        zhHant: '正在更新 Redmine 狀態與閉環欄位...',
        en: 'Updating Redmine status & fields...',
      );
  String closeSubmittedSnack(int id) => _t(
        zh: '#$id 整改闭环提交成功！',
        zhHant: '#$id 整改閉環提交成功！',
        en: 'Issue #$id closed/updated successfully!',
      );
  String get closeFailedTitle =>
      _t(zh: '上传失败', zhHant: '上傳失敗', en: 'Upload Failed');
  String closeFailedNetworkBody(String err) => _t(
        zh: '提交闭环时连接异常（$err）。\n是否先保存到离线草稿箱？',
        zhHant: '提交閉環時連線異常（$err）。\n是否先儲存到離線草稿箱？',
        en: 'Connection error while updating ($err).\nSave to Outbox for later?',
      );
  String closeDraftSummary(int id, String subject) =>
      _t(zh: '闭环 #$id: $subject', zhHant: '閉環 #$id: $subject', en: 'Close #$id: $subject');
  String get closeDraftSavedSnack => _t(
        zh: '闭环草稿已保存至离线草稿箱',
        zhHant: '閉環草稿已儲存至離線草稿箱',
        en: 'Close draft saved to Outbox',
      );
  String get submitCloseButton =>
      _t(zh: '提交闭环', zhHant: '提交閉環', en: 'Submit Close');
  String get captureFailedPrefix =>
      _t(zh: '拍照失败: ', zhHant: '拍照失敗: ', en: 'Capture failed: ');
  String uploadingClosedPhotoProgress(int current, int total) => _t(
        zh: '正在上传闭环照片 ($current/$total)...',
        zhHant: '正在上傳閉環照片 ($current/$total)...',
        en: 'Uploading closed photo ($current/$total)...',
      );

  // === Outbox Screen ===
  String outboxTitle(int count) => _t(
        zh: '离线草稿箱 ($count)',
        zhHant: '離線草稿箱 ($count)',
        en: 'Offline Outbox ($count)',
      );
  String get syncAllButton =>
      _t(zh: '一键全部同步', zhHant: '一鍵全部同步', en: 'Sync All');
  String get startingBatchSync => _t(
        zh: '开始批量同步离线草稿...',
        zhHant: '開始批次同步離線草稿...',
        en: 'Starting batch sync...',
      );
  String syncSummarySnack(int ok, int failed) => _t(
        zh: '同步完成：成功 $ok 条，失败 $failed 条',
        zhHant: '同步完成：成功 $ok 條，失敗 $failed 條',
        en: 'Sync done: $ok succeeded, $failed failed',
      );
  String get serverNotFoundForDraft => _t(
        zh: '找不到对应的服务器配置',
        zhHant: '找不到對應的伺服器設定',
        en: 'Server configuration not found',
      );
  String syncedSingleSnack(String summary) =>
      _t(zh: '已同步：$summary', zhHant: '已同步：$summary', en: 'Synced: $summary');
  String syncFailedSnack(String err) =>
      _t(zh: '同步失败：$err', zhHant: '同步失敗：$err', en: 'Sync failed: $err');
  String get emptyOutboxMsg => _t(
        zh: '离线草稿箱为空\n弱网环境拍照/闭环可先暂存此处',
        zhHant: '離線草稿箱為空\n弱網環境拍照/閉環可先暫存此處',
        en: 'Outbox is empty.\nDrafts saved offline appear here.',
      );
  String get draftTypeClose =>
      _t(zh: '闭环传图', zhHant: '閉環傳圖', en: 'Close');
  String get draftTypeCreate =>
      _t(zh: '新建问题', zhHant: '新建問題', en: 'New Issue');
  String draftPhotoCount(int count) =>
      _t(zh: '$count 张照片', zhHant: '$count 張照片', en: '$count photos');
  String lastFailureReason(String msg) => _t(
        zh: '上次失败原因: $msg',
        zhHant: '上次失敗原因: $msg',
        en: 'Last error: $msg',
      );
  String get syncNowButton =>
      _t(zh: '立即同步', zhHant: '立即同步', en: 'Sync Now');
  String get editDraftButton =>
      _t(zh: '编辑', zhHant: '編輯', en: 'Edit');
  String get editDraftTitle =>
      _t(zh: '编辑离线草稿', zhHant: '編輯離線草稿', en: 'Edit Draft');
  String editCloseDraftTitle(int id) =>
      _t(zh: '编辑闭环草稿 #$id', zhHant: '編輯閉環草稿 #$id', en: 'Edit Close Draft #$id');
  String get saveDraftChangesButton =>
      _t(zh: '保存修改', zhHant: '儲存修改', en: 'Save Changes');
  String get draftUpdatedSnack => _t(
        zh: '草稿修改已保存',
        zhHant: '草稿修改已儲存',
        en: 'Draft changes saved',
      );
  String get loadingFieldSchemaHint => _t(
        zh: '正在同步项目字段配置...',
        zhHant: '正在同步專案欄位設定...',
        en: 'Loading field schema...',
      );
  String get searchOrTypeCustomHint => _t(
        zh: '搜索选项，或直接输入新内容...',
        zhHant: '搜尋選項，或直接輸入新內容...',
        en: 'Search options or type a custom value...',
      );
  String useCustomValueOption(String value) => _t(
        zh: '使用手动输入：“$value”',
        zhHant: '使用手動輸入：「$value」',
        en: 'Use custom value: "$value"',
      );
  String get noMatchingOptionsCustomHint => _t(
        zh: '无匹配历史选项，点击上方卡片可直接使用输入值',
        zhHant: '無符合的歷史選項，點擊上方卡片即可直接使用輸入值',
        en: 'No matching option; tap the card above to use your typed value',
      );
  String get historyFallbackFieldHint => _t(
        zh: '来自历史工单选项，支持下拉选择或手动输入',
        zhHant: '來自歷史工單選項，支援下拉選擇或手動輸入',
        en: 'Options from history · pick or type custom value',
      );
  String get metadataUnavailableForEdit => _t(
        zh: '尚未缓存该服务器的项目元数据，请先联网刷新后再编辑',
        zhHant: '尚未快取該伺服器的專案中繼資料，請先連線重新整理後再編輯',
        en: 'Project metadata is not cached yet; connect once before editing',
      );
  String get legacyValidation422Summary => _t(
        zh: '表单校验未通过（422），可能缺少必填字段，请点击「编辑」补充后重试',
        zhHant: '表單驗證未通過（422），可能缺少必填欄位，請點擊「編輯」補充後重試',
        en: 'Validation failed (422). Required fields may be missing — tap Edit to complete.',
      );

  // === My Tasks Screen ===
  String get myTasksTitle =>
      _t(zh: '我的任务', zhHant: '我的任務', en: 'My Tasks');
  String get myTasksTooltip =>
      _t(zh: '我的任务', zhHant: '我的任務', en: 'My Tasks');
  String get myTasksIssuesSection =>
      _t(zh: '问题', zhHant: '問題', en: 'Issues');
  String get myTasksColOpen =>
      _t(zh: '打开', zhHant: '開啟', en: 'Open');
  String get myTasksColClosed =>
      _t(zh: '已关闭', zhHant: '已關閉', en: 'Closed');
  String get myTasksColTotal =>
      _t(zh: '合计', zhHant: '合計', en: 'Total');
  String get myTasksRowAssigned =>
      _t(zh: '被指派的问题', zhHant: '被指派的問題', en: 'Assigned to me');
  String get myTasksRowReported =>
      _t(zh: '已报告的问题', zhHant: '已回報的問題', en: 'Reported by me');
  String myTasksCurrentUser(String name) => _t(
        zh: '当前账号：$name',
        zhHant: '目前帳號：$name',
        en: 'Signed in as: $name',
      );
  String myTasksListHeader(String rowLabel, String statusLabel, int count) =>
      _t(
        zh: '$rowLabel · $statusLabel（共 $count 条）',
        zhHant: '$rowLabel · $statusLabel（共 $count 筆）',
        en: '$rowLabel · $statusLabel ($count)',
      );
  String get myTasksEmptyMsg => _t(
        zh: '当前分类下暂无问题\n可点击上方汇总表中的其他数字切换查看',
        zhHant: '目前分類下暫無問題\n可點擊上方彙總表中的其他數字切換查看',
        en: 'No issues in this view.\nTap another count in the table above to switch.',
      );
  String myTasksDueDateChip(String date) => _t(
        zh: '计划: $date',
        zhHant: '計畫: $date',
        en: 'Due: $date',
      );
  String issueUpdatedAtChip(String time) => _t(
        zh: '更新: $time',
        zhHant: '更新: $time',
        en: 'Updated: $time',
      );
  String issueCreatedAtChip(String time) => _t(
        zh: '创建: $time',
        zhHant: '建立: $time',
        en: 'Created: $time',
      );
  String myTasksAssigneeChip(String name) => _t(
        zh: '指派: $name',
        zhHant: '指派: $name',
        en: 'Assignee: $name',
      );
  String myTasksDateFilterPrefix(String fieldLabel) => _t(
        zh: '时间筛选: $fieldLabel',
        zhHant: '時間篩選: $fieldLabel',
        en: 'Date: $fieldLabel',
      );
  String myTasksDateFieldLabel(IssueDateFilterField field) {
    switch (field) {
      case IssueDateFilterField.createdOn:
        return _t(zh: '创建日期', zhHant: '建立日期', en: 'Created');
      case IssueDateFilterField.updatedOn:
        return _t(zh: '更新日期', zhHant: '更新日期', en: 'Updated');
      case IssueDateFilterField.dueDate:
        return _t(zh: '计划日期', zhHant: '計畫日期', en: 'Due Date');
    }
  }
  String get myTasksDatePresetAll => _t(zh: '全部', zhHant: '全部', en: 'All');
  String get myTasksDatePreset7d =>
      _t(zh: '近7天', zhHant: '近7天', en: 'Last 7d');
  String get myTasksDatePreset30d =>
      _t(zh: '近30天', zhHant: '近30天', en: 'Last 30d');
  String get myTasksDatePresetThisMonth =>
      _t(zh: '本月', zhHant: '本月', en: 'This Month');
  String get myTasksDatePresetCustom =>
      _t(zh: '自定义', zhHant: '自訂', en: 'Custom');
  String get myTasksDateRangeClearTooltip => _t(
        zh: '清除时间段筛选',
        zhHant: '清除時間區間篩選',
        en: 'Clear date filter',
      );
  String get myTasksDatePickerHelp => _t(
        zh: '选择筛选起止日期',
        zhHant: '選擇篩選起止日期',
        en: 'Select date range',
      );
  String myTasksCreatedDateChip(String date) => _t(
        zh: '创建: $date',
        zhHant: '建立: $date',
        en: 'Created: $date',
      );
  String myTasksUpdatedDateChip(String date) => _t(
        zh: '更新: $date',
        zhHant: '更新: $date',
        en: 'Updated: $date',
      );
  String get refresh => _t(zh: '刷新', zhHant: '重新整理', en: 'Refresh');
  String loadFailed(String err) =>
      _t(zh: '加载失败：$err', zhHant: '載入失敗：$err', en: 'Load failed: $err');

  // === Photo Annotate Screen ===
  String get annotateScreenTitle => _t(
        zh: '红笔标注与工程水印',
        zhHant: '紅筆標註與工程浮水印',
        en: 'Annotate & Watermark',
      );
  String get undoStrokeTooltip =>
      _t(zh: '撤销一笔', zhHant: '復原一筆', en: 'Undo');
  String get clearStrokesTooltip =>
      _t(zh: '清空标注', zhHant: '清空標註', en: 'Clear');
  String get saveAnnotationErrorPrefix => _t(
        zh: '保存标注失败: ',
        zhHant: '儲存標註失敗: ',
        en: 'Failed to save annotation: ',
      );
  String get toolCircle => _t(zh: '圆圈', zhHant: '圓圈', en: 'Circle');
  String get toolRect => _t(zh: '方框', zhHant: '方框', en: 'Rect');
  String get toolArrow => _t(zh: '箭头', zhHant: '箭頭', en: 'Arrow');
  String get toolFreehand => _t(zh: '画笔', zhHant: '畫筆', en: 'Pen');
  String get overlayWatermarkToggle => _t(
        zh: '叠加现场工程水印 (时间 / 项目 / 单元专业)',
        zhHant: '疊加現場工程浮水印 (時間 / 專案 / 單元專業)',
        en: 'Overlay watermark (Time / Project / Unit)',
      );

  // === Voice Input Widget ===
  String get voiceModeCloudTooltip =>
      _t(zh: '云端录音转写', zhHant: '雲端錄音轉寫', en: 'Cloud ASR');
  String get voiceModeSystemTooltip =>
      _t(zh: '语音转文字', zhHant: '語音轉文字', en: 'Voice input');
  String get stopVoiceTooltip =>
      _t(zh: '停止语音录入', zhHant: '停止語音錄入', en: 'Stop recording');
  String voiceTranscribeFailed(String err) => _t(
        zh: '语音转写失败: $err',
        zhHant: '語音轉寫失敗: $err',
        en: 'Transcription failed: $err',
      );
  String voiceHintPrefix(String msg) => _t(
        zh: '语音识别提示: $msg',
        zhHant: '語音識別提示: $msg',
        en: 'Voice input: $msg',
      );
  String get voiceTranscribingCloudMsg => _t(
        zh: '正在调用云端识别语音为文字...',
        zhHant: '正在呼叫雲端識別語音為文字...',
        en: 'Transcribing audio via cloud...',
      );
  String voiceRecognizingPartial(String text) => _t(
        zh: '识别中: $text',
        zhHant: '識別中: $text',
        en: 'Listening: $text',
      );
  String get voiceCloudRecordingMsg => _t(
        zh: '正在录音... 说完请再次点击红色停止按钮',
        zhHant: '正在錄音... 說完請再次點擊紅色停止按鈕',
        en: 'Recording... Tap stop when finished',
      );
  String get voiceSystemListeningMsg => _t(
        zh: '正在聆听中文语音，请直接说话...',
        zhHant: '正在聆聽中文語音，請直接說話...',
        en: 'Listening (Chinese primary)... Speak now',
      );

  // === Settings Screen ===
  String get settingsScreenTitle =>
      _t(zh: '应用设置与语言', zhHant: '應用設定與語言', en: 'App Settings');
  String get settingsSecLanguage =>
      _t(zh: '1. 界面语言设置', zhHant: '1. 介面語言設定', en: '1. Display Language');
  String get uiLanguageDropdownLabel =>
      _t(zh: '显示语言', zhHant: '顯示語言', en: 'Interface Language');
  String get uiLanguageHint => _t(
        zh: '支持简体中文、繁體中文与英文即时切换；「跟随系统」默认回退为简体中文。',
        zhHant: '支援簡體中文、繁體中文與英文即時切換；「跟隨系統」預設回退為簡體中文。',
        en: 'Switch UI between Simplified Chinese, Traditional Chinese, and English.',
      );
  String get settingsSecPhoto =>
      _t(zh: '2. 照片压缩设置', zhHant: '2. 照片壓縮設定', en: '2. Photo Compression');
  String get photoMaxDimDesc => _t(
        zh: '上传照片最大边长（自动按 EXIF 校正方向）',
        zhHant: '上傳照片最大邊長（自動依 EXIF 校正方向）',
        en: 'Max edge size (auto-rotates by EXIF)',
      );
  String get rec1600Label =>
      _t(zh: '1600px 推荐', zhHant: '1600px 推薦', en: '1600px');
  String get settingsSecWatermark => _t(
        zh: '3. 工程现场水印（拍照/标注时可随时开关）',
        zhHant: '3. 工程現場浮水印（拍照/標註時可隨時開關）',
        en: '3. Field Watermark',
      );
  String get wmDefaultEnableTitle =>
      _t(zh: '默认开启工程水印', zhHant: '預設開啟工程浮水印', en: 'Enable watermark by default');
  String get wmDefaultEnableSubtitle => _t(
        zh: '左下角叠加时间、项目、单元/专业',
        zhHant: '左下角疊加時間、專案、單元/專業',
        en: 'Shows time, project & unit on bottom-left',
      );
  String get wmShowTime =>
      _t(zh: '显示拍摄时间', zhHant: '顯示拍攝時間', en: 'Show capture time');
  String get wmShowProject =>
      _t(zh: '显示项目名称', zhHant: '顯示專案名稱', en: 'Show project name');
  String get wmShowUnit =>
      _t(zh: '显示单元号 / 专业', zhHant: '顯示單元號 / 專業', en: 'Show unit / discipline');
  String get wmCustomTextLabel => _t(
        zh: '自定义附加水印字样（可选）',
        zhHant: '自訂附加浮水印字樣（選填）',
        en: 'Custom watermark text (optional)',
      );
  String get wmCustomTextHint => _t(
        zh: '如：现场巡检 · 区域 A',
        zhHant: '如：現場巡檢 · 區域 A',
        en: 'e.g. Field Inspection · Area A',
      );
  String get settingsSecVoice => _t(
        zh: '4. 语音转文字模式（双模切换）',
        zhHant: '4. 語音轉文字模式（雙模切換）',
        en: '4. Voice-to-Text Mode',
      );
  String get voiceModeSystemBtn => _t(
        zh: '系统语音 (中文)',
        zhHant: '系統語音 (中文)',
        en: 'System (CN)',
      );
  String get voiceModeCloudBtn => _t(
        zh: '云端转写 API',
        zhHant: '雲端轉寫 API',
        en: 'Cloud ASR',
      );
  String get voiceModeSystemNote => _t(
        zh: '本机系统语音默认以中文为主（不额外增大安装包体积）；如需英文或高精度专业术语识别，可切换上方「云端转写 API」并选择英文/多语种。',
        zhHant: '本機系統語音預設以中文為主（不額外增大安裝包體積）；如需英文或高精度專業術語識別，可切換上方「雲端轉寫 API」並選擇英文/多語種。',
        en: 'On-device speech recognition stays Chinese-first to keep APK size compact. Switch to "Cloud ASR" above for English or multi-language transcription.',
      );
  String get cloudAsrProviderLabel =>
      _t(zh: '转写接口协议', zhHant: '轉寫介面協定', en: 'ASR Protocol');
  String get cloudAsrWhisperLabel => _t(
        zh: 'OpenAI Whisper 兼容 (OpenAI/硅基流动)',
        zhHant: 'OpenAI Whisper 相容 (OpenAI/矽基流動)',
        en: 'OpenAI Whisper Compatible',
      );
  String get cloudAsrGeminiLabel => 'Google Gemini API';
  String get cloudAsrLanguageFieldLabel => _t(
        zh: '云端转写语言',
        zhHant: '雲端轉寫語言',
        en: 'Cloud Transcription Language',
      );
  String get cloudAsrBaseUrlLabel => _t(
        zh: '接口地址 (Base URL)',
        zhHant: '介面位址 (Base URL)',
        en: 'Base URL',
      );
  String get cloudAsrModelLabel =>
      _t(zh: '模型名 (Model)', zhHant: '模型名 (Model)', en: 'Model');
  String get cloudAsrApiKeyLabel =>
      _t(zh: '转写 API Key', zhHant: '轉寫 API Key', en: 'ASR API Key');
  String get settingsSecHelp => _t(
        zh: '5. 校验记忆与使用帮助',
        zhHant: '5. 驗證記憶與使用說明',
        en: '5. Validation Memory & Help',
      );
  String get clearLearnedRequiredTitle => _t(
        zh: '清除已记住的必填字段规则',
        zhHant: '清除已記住的必填欄位規則',
        en: 'Clear Learned Required Fields',
      );
  String get clearLearnedRequiredSubtitle => _t(
        zh: '当服务器工作流或必填字段调整后可点此重置',
        zhHant: '當伺服器工作流或必填欄位調整後可點此重設',
        en: 'Reset locally cached 422 required field markers',
      );
  String get clearedLearnedRequiredSnack => _t(
        zh: '已清除所有本地记住的必填字段规则',
        zhHant: '已清除所有本機記住的必填欄位規則',
        en: 'Cleared learned required field rules',
      );
  String get openHelpTileTitle => _t(
        zh: '使用帮助、常见问题与开发者信息',
        zhHant: '使用說明、常見問題與開發者資訊',
        en: 'User Guide, FAQ & Developer Info',
      );
  String helpTileSubtitle(String version) => _t(
        zh: 'v$version · 隐私说明与开源许可',
        zhHant: 'v$version · 隱私聲明與開源許可',
        en: 'v$version · Privacy & Licenses',
      );

  // === Help & About Screen ===
  String get helpScreenTitle =>
      _t(zh: '使用帮助', zhHant: '使用說明', en: 'Help & About');
  String get quickGuideTitle =>
      _t(zh: '快速上手指南', zhHant: '快速上手指南', en: 'Quick Start Guide');
  String get guideStep1Title => _t(
        zh: '配置 Redmine 服务器与认证',
        zhHant: '設定 Redmine 伺服器與認證',
        en: 'Configure Redmine Server',
      );
  String get guideStep1Detail => _t(
        zh: '使用前请务必确认 Redmine 服务器后台已勾选「启用 REST web service」（Redmine 7.0：管理 → 配置 → 集成；旧版：管理 → 配置 → API），即使使用账号密码登录也必须开启。随后输入站点地址（如 https://redmine.example.com），填写个人 API Key 或账号密码，保存后即可自动同步项目、跟踪类型与自定义字段。',
        zhHant: '使用前請務必確認 Redmine 伺服器後台已勾選「啟用 REST web service」（Redmine 7.0：管理 → 設定 → 整合；舊版：管理 → 設定 → API），即使使用帳號密碼登入也必須開啟。隨後輸入站點位址（如 https://redmine.example.com），填寫個人 API Key 或帳號密碼，儲存後即可自動同步專案、追蹤類型與自訂欄位。',
        en: 'Before using the app, ensure "Enable REST web service" is enabled on your Redmine server (Redmine 7.0: Administration → Settings → Integrations; older: Administration → Settings → API) — this is required even for username/password login. Then enter your Redmine URL and API Key or credentials to sync projects, trackers, and custom fields.',
      );
  String get guideStep2Title => _t(
        zh: '现场拍照、红笔圈注与语音录入',
        zhHant: '現場拍照、紅筆圈註與語音錄入',
        en: 'Photo Markup, Voice & Validation',
      );
  String get guideStep2Detail => _t(
        zh: '点击列表右下角「拍照录问题」，支持拍照/相册选图、红笔标注与工程水印；录入时会前置校验 Unit 等必填项；点击麦克风可语音转文字。',
        zhHant: '點擊列表右下角「拍照錄問題」，支援拍照/相簿選圖、紅筆標註與工程浮水印；錄入時會前置驗證 Unit 等必填項；點擊麥克風可語音轉文字。',
        en: 'Tap "Report Issue" to capture/annotate photos with watermarks. Required fields (such as Unit) are validated before uploading photos.',
      );
  String get guideStep3Title => _t(
        zh: '查看详情、完整记录与拍照闭环',
        zhHant: '查看詳情、完整紀錄與拍照閉環',
        en: 'View Details & Close Issues',
      );
  String get guideStep3Detail => _t(
        zh: '在问题详情页可对照查看整改前后图片及完整的历史变更记录（支持按「历史记录 / 说明 / 更改属性」筛选），点击底部「拍照闭环」即可上传整改照片并默认更新为待验证（Completed）。',
        zhHant: '在問題詳情頁可對照查看整改前後圖片及完整的歷史變更紀錄（支援依「歷史紀錄 / 說明 / 變更屬性」篩選），點擊底部「拍照閉環」即可上傳整改照片並預設更新為待驗證（Completed）。',
        en: 'Compare As-found vs. Closed photos, inspect filtered journal history, and tap "Close Issue" to upload completion photos.',
      );
  String get guideStep4Title => _t(
        zh: '离线草稿箱与弱网断点续传',
        zhHant: '離線草稿箱與弱網斷點續傳',
        en: 'Offline Outbox & Resume',
      );
  String get guideStep4Detail => _t(
        zh: '地下室或无信号区域可先点击「存草稿箱」，照片与表单将保存在本地 SQLite；恢复网络后进入顶部草稿箱一键同步，已上传成功的图片 token 会自动记忆避免重复上传。',
        zhHant: '地下室或無訊號區域可先點擊「存草稿箱」，照片與表單將儲存在本機 SQLite；恢復網路後進入頂部草稿箱一鍵同步，已上傳成功的圖片 token 會自動記憶避免重複上傳。',
        en: 'Use "Save Draft" in poor signal areas; uploaded photo tokens are persisted in SQLite so retries never re-upload completed photos.',
      );
  String get faqSectionTitle =>
      _t(zh: '常见问题（FAQ）', zhHant: '常見問題（FAQ）', en: 'FAQ');
  String get faqRestApiQ => _t(
        zh: '为什么必须在 Redmine 服务器开启 REST API？账号密码登录也需要吗？',
        zhHant: '為什麼必須在 Redmine 伺服器開啟 REST API？帳號密碼登入也需要嗎？',
        en: 'Why must REST API be enabled on Redmine? Is it needed for password login too?',
      );
  String get faqRestApiA => _t(
        zh: '是的。本应用所有读写操作均通过 Redmine REST API 通信，服务器必须开启 REST web service 方可正常使用。若未开启，即使使用账号密码（Basic Auth）登录，服务端也会忽略认证并降级为匿名访问，导致拍照上传或提交时报 HTTP 403。请用管理员账号在后台开启：Redmine 7.0 及以上位于「管理 → 配置 → 集成」，6.1 及更早版本位于「管理 → 配置 → API」，勾选「启用 REST web service」并保存。',
        zhHant: '是的。本應用所有讀寫操作均透過 Redmine REST API 通訊，伺服器必須開啟 REST web service 方可正常使用。若未開啟，即使使用帳號密碼（Basic Auth）登入，伺服器也會忽略認證並降級為匿名存取，導致拍照上傳或提交時報 HTTP 403。請用管理員帳號在後台開啟：Redmine 7.0 及以上位於「管理 → 設定 → 整合」，6.1 及更早版本位於「管理 → 設定 → API」，勾選「啟用 REST web service」並儲存。',
        en: 'Yes. All read/write operations use the Redmine REST API, so the server must have REST web service enabled before the app can work. Otherwise, even username/password (Basic Auth) logins are ignored and fall back to anonymous access, causing HTTP 403 errors on uploads or submissions. Sign in as an admin and check "Enable REST web service" under Administration → Settings → Integrations (Redmine 7.0+) or Administration → Settings → API (Redmine 6.1 and earlier), then save.',
      );
  String get faq1Q => _t(
        zh: '如何获取 Redmine 个人 API Key？',
        zhHant: '如何取得 Redmine 個人 API Key？',
        en: 'How do I get my Redmine API Key?',
      );
  String get faq1A => _t(
        zh: '使用浏览器登录您的 Redmine 站点，点击右上角「我的账号（My account）」，在页面右侧找到「API 访问密钥（API access key）」并点击「显示」，将密钥复制粘贴到服务器配置中即可。',
        zhHant: '使用瀏覽器登入您的 Redmine 站點，點擊右上角「我的帳號（My account）」，在頁面右側找到「API 存取金鑰（API access key）」並點擊「顯示」，將金鑰複製貼到伺服器設定中即可。',
        en: 'Sign in to Redmine on the web, open "My account", click "Show" under "API access key" on the right panel, and paste it here.',
      );
  String get faq2Q => _t(
        zh: '为什么部分项目拍照提示作为「普通附件」上传？',
        zhHant: '為什麼部分專案拍照提示作為「一般附件」上傳？',
        en: 'Why do some projects upload photos as standard attachments?',
      );
  String get faq2A => _t(
        zh: 'App 会根据您当前所选项目自动读取启用的文件类型（Attachment）自定义字段。如果该项目未配置 As-found / Closed picture 等图片自定义字段，照片会自动作为问题标准附件上传，确保现场图片不会丢失。',
        zhHant: 'App 會依目前所選專案自動讀取啟用的檔案類型（Attachment）自訂欄位。若該專案未設定 As-found / Closed picture 等圖片自訂欄位，照片會自動作為標準附件上傳，確保現場圖片不遺失。',
        en: 'If a project has no enabled Attachment-format custom fields (like As-found/Closed picture), photos automatically upload as standard issue attachments.',
      );
  String get faq3Q => _t(
        zh: '语音转文字无法启动或需要识别英文怎么办？',
        zhHant: '語音轉文字無法啟動或需要識別英文怎麼辦？',
        en: 'How do I fix unavailable voice input or use English ASR?',
      );
  String get faq3A => _t(
        zh: '本机系统语音以中文为主以控制安装包体积；若部分机型不支持系统语音或现场需要英文转写，请在「设置 → 语音转文字模式」切换为「云端转写 API」（支持 Whisper 兼容接口或 Gemini，并可选英文/多语种）。',
        zhHant: '本機系統語音以中文為主以控制安裝包體積；若部分機型不支援系統語音或現場需要英文轉寫，請在「設定 → 語音轉文字模式」切換為「雲端轉寫 API」（支援 Whisper 相容介面或 Gemini，並可選英文/多語種）。',
        en: 'Local speech recognition stays Chinese-first to keep APK small. Switch to "Cloud ASR" in Settings to use Whisper/Gemini with English or Auto language.',
      );
  String get faq4Q => _t(
        zh: '离线草稿与照片保存在哪里？',
        zhHant: '離線草稿與照片儲存在哪裡？',
        en: 'Where are offline drafts and photos stored?',
      );
  String get faq4A => _t(
        zh: '草稿数据存储在应用沙盒私有目录的本地 SQLite 数据库中，压缩标注后的照片保存在应用私有文档目录，同步成功后会自动清理草稿记录。',
        zhHant: '草稿資料儲存在應用沙盒私有目錄的本機 SQLite 資料庫中，壓縮標註後的照片儲存在應用私有文件目錄，同步成功後會自動清理草稿紀錄。',
        en: 'Drafts and compressed photos live inside the app private sandbox (SQLite & app documents) and are cleaned up after sync succeeds.',
      );
  String get developerSectionTitle =>
      _t(zh: '开发者信息', zhHant: '開發者資訊', en: 'Developer & About');
  String get infoLabelAppName =>
      _t(zh: '应用名称', zhHant: '應用名稱', en: 'App Name');
  String get infoLabelVersion =>
      _t(zh: '当前版本', zhHant: '目前版本', en: 'Version');
  String get infoLabelDeveloper =>
      _t(zh: '开发者', zhHant: '開發者', en: 'Developer');
  String get infoLabelTechStack =>
      _t(zh: '技术栈', zhHant: '技術堆疊', en: 'Tech Stack');
  String get privacyNoticeTitle =>
      _t(zh: '隐私与数据安全声明', zhHant: '隱私與資料安全聲明', en: 'Privacy & Data Security');
  String get privacyNoticeBody => _t(
        zh: '本应用为纯客户端直连工具。您的服务器地址、登录凭证、现场照片、录音与问题数据仅保存在本机设备，并直接与您自行配置的 Redmine 服务器或语音转写服务通信；开发者不搭建中转服务器，也不收集、存储或共享任何个人及业务数据。',
        zhHant: '本應用為純用戶端直連工具。您的伺服器位址、登入憑證、現場照片、錄音與問題資料僅儲存在本機裝置，並直接與您自行設定的 Redmine 伺服器或語音轉寫服務通訊；開發者不架設中繼伺服器，亦不收集、儲存或分享任何個人及業務資料。',
        en: 'This app connects directly from your device. Server URLs, credentials, photos, audio, and issue data stay on your device and communicate only with your configured Redmine or ASR endpoints.',
      );
  String get viewOpenSourceLicenses =>
      _t(zh: '查看开源软件许可', zhHant: '查看開源軟體授權', en: 'Open Source Licenses');
  String get infoLabelGithub =>
      _t(zh: 'GitHub 仓库', zhHant: 'GitHub 倉庫', en: 'GitHub');
  String get copyGithubUrlTooltip =>
      _t(zh: '复制 GitHub 地址', zhHant: '複製 GitHub 位址', en: 'Copy GitHub URL');
  String get copiedGithubUrlMessage => _t(
        zh: '已复制 GitHub 仓库地址',
        zhHant: '已複製 GitHub 倉庫位址',
        en: 'GitHub repository URL copied',
      );
  String get openUrlFailedMessage => _t(
        zh: '无法调起系统浏览器，请复制链接后手动打开',
        zhHant: '無法開啟系統瀏覽器，請複製連結後手動開啟',
        en: 'Could not open browser. Copy the link to open manually.',
      );
  String get checkForUpdates =>
      _t(zh: '检查更新', zhHant: '檢查更新', en: 'Check for Updates');
  String get checkingForUpdates =>
      _t(zh: '正在检查...', zhHant: '檢查中...', en: 'Checking...');
  String alreadyLatestVersion(String version) => _t(
        zh: '当前已是最新版本 (v$version)',
        zhHant: '目前已是最新版本 (v$version)',
        en: 'You are on the latest version (v$version)',
      );
  String get updateCheckFailedTitle =>
      _t(zh: '检查更新失败', zhHant: '檢查更新失敗', en: 'Update Check Failed');
  String updateCheckFailedBody(String detail) => _t(
        zh: '已尝试直连 GitHub 与内置加速镜像，均未获取到版本信息。\n原因：$detail\n\n您可以直接前往浏览器查看最新 Release 或复制地址。',
        zhHant: '已嘗試直連 GitHub 與內建加速鏡像，皆無法取得版本資訊。\n原因：$detail\n\n您可直接前往瀏覽器查看最新 Release 或複製位址。',
        en: 'Failed to reach GitHub directly and via fallback mirrors.\nDetails: $detail\n\nYou can open the Releases page in your browser or copy the link.',
      );
  String get updateAvailableTitle =>
      _t(zh: '发现新版本', zhHant: '發現新版本', en: 'Update Available');
  String updateVersionChange(String current, String latest) =>
      'v$current → v$latest';
  String get updateChannelRelease =>
      _t(zh: '正式版通道', zhHant: '正式版通道', en: 'Release build');
  String get updateChannelDebug =>
      _t(zh: 'Debug 调试通道', zhHant: 'Debug 偵錯通道', en: 'Debug build');
  String get updateReleaseNotesTitle =>
      _t(zh: '更新日志', zhHant: '更新日誌', en: 'Release Notes');
  String get updateNoReleaseNotes => _t(
        zh: '暂无详细更新说明，可前往 GitHub Releases 页面查看完整变更。',
        zhHant: '暫無詳細更新說明，可前往 GitHub Releases 頁面查看完整變更。',
        en: 'No release notes provided. View full details on GitHub Releases.',
      );
  String updatePackageLabel(String name, String sizeText) => sizeText.isEmpty
      ? _t(zh: '安装包：$name', zhHant: '安裝包：$name', en: 'Package: $name')
      : _t(
          zh: '安装包：$name（$sizeText）',
          zhHant: '安裝包：$name（$sizeText）',
          en: 'Package: $name ($sizeText)',
        );
  String get updateDownloadAndInstall =>
      _t(zh: '立即下载并安装', zhHant: '立即下載並安裝', en: 'Download & Install');
  String get updateDownloadingDirect =>
      _t(zh: '正在从 GitHub 下载...', zhHant: '正在從 GitHub 下載...', en: 'Downloading from GitHub...');
  String updateDownloadingMirror(String mirror) => _t(
        zh: '直连受限，已自动切换镜像 ($mirror) 下载...',
        zhHant: '直連受限，已自動切換鏡像 ($mirror) 下載...',
        en: 'Direct failed, downloading via mirror ($mirror)...',
      );
  String get updateVerifyingApk => _t(
        zh: '正在校验安装包完整性 (SHA-256)...',
        zhHant: '正在驗證安裝包完整性 (SHA-256)...',
        en: 'Verifying package integrity (SHA-256)...',
      );
  String get updateInstallingApk => _t(
        zh: '校验通过，正在拉起系统安装器...',
        zhHant: '驗證通過，正在啟動系統安裝程式...',
        en: 'Verified. Launching Android installer...',
      );
  String get updateCancelDownload =>
      _t(zh: '取消下载', zhHant: '取消下載', en: 'Cancel');
  String get updateDownloadCancelled =>
      _t(zh: '已取消下载', zhHant: '已取消下載', en: 'Download cancelled');
  String updateDownloadFailed(String detail) => _t(
        zh: '下载或校验失败：$detail',
        zhHant: '下載或驗證失敗：$detail',
        en: 'Download or verification failed: $detail',
      );
  String get updatePermissionTitle =>
      _t(zh: '需要开启应用安装权限', zhHant: '需要開啟應用程式安裝權限', en: 'Install Permission Required');
  String get updatePermissionBody => _t(
        zh: '安装包已下载并校验通过。请在系统设置中允许「安装未知应用」，返回后点击「继续安装」即可。',
        zhHant: '安裝包已下載並驗證通過。請在系統設定中允許「安裝未知應用程式」，返回後點擊「繼續安裝」即可。',
        en: 'APK downloaded and verified. Allow "Install unknown apps" in system settings, then tap Continue Install.',
      );
  String get updateOpenPermissionSettings =>
      _t(zh: '去开启权限', zhHant: '前往開啟權限', en: 'Open Settings');
  String get updateContinueInstall =>
      _t(zh: '已授权，继续安装', zhHant: '已授權，繼續安裝', en: 'Continue Install');
  String get updateInstallLaunchFailed => _t(
        zh: '无法拉起系统安装器，请尝试点击继续安装或在浏览器下载安装。',
        zhHant: '無法啟動系統安裝程式，請重試或在瀏覽器下載安裝。',
        en: 'Could not launch system installer. Please retry or download via browser.',
      );
  String get updateMissingDebugApkNotice => _t(
        zh: '当前运行为 Debug 调试版，该 Release 暂未上传对应的 Debug APK。请点击下方「浏览器打开」手动查看。',
        zhHant: '目前執行為 Debug 偵錯版，該 Release 暫未上傳對應的 Debug APK。請點擊下方「瀏覽器開啟」手動查看。',
        en: 'Running Debug build, and no matching Debug APK was uploaded for this release. Open in browser to view.',
      );
  String get updateIosNotice => _t(
        zh: 'iOS 版需下载无签名 IPA 后通过 Sideloadly / AltStore 重签安装，请前往 GitHub Releases 页面获取。',
        zhHant: 'iOS 版需下載無簽名 IPA 後透過 Sideloadly / AltStore 重簽安裝，請前往 GitHub Releases 頁面取得。',
        en: 'iOS requires downloading the unsigned IPA and re-signing with Sideloadly / AltStore. Open GitHub Releases to download.',
      );
  String get updateWebNotice => _t(
        zh: '当前为 Web 端：仓库内 build/web 已随版本同步更新，可拉取最新仓库代码或查看 GitHub Releases 发布包。',
        zhHant: '目前為 Web 端：倉庫內 build/web 已隨版本同步更新，可拉取最新倉庫程式碼或查看 GitHub Releases 發布包。',
        en: 'On Web: update your deployed build/web/ or view the full release assets on GitHub Releases.',
      );
  String get updateOpenInBrowser =>
      _t(zh: '浏览器打开', zhHant: '瀏覽器開啟', en: 'Open in Browser');
  String get updateCopyLink =>
      _t(zh: '复制链接', zhHant: '複製連結', en: 'Copy Link');
  String get updateCopiedLinkMessage =>
      _t(zh: '已复制下载地址', zhHant: '已複製下載位址', en: 'Download link copied');
  String get updateLater =>
      _t(zh: '稍后再说', zhHant: '稍後再說', en: 'Later');

  // --- Issue Edit & Delete (Web-aligned Permissions) ---
  String get editIssueAction => _t(zh: '编辑问题', zhHant: '編輯問題', en: 'Edit Issue');
  String get deleteIssueAction =>
      _t(zh: '删除问题', zhHant: '刪除問題', en: 'Delete Issue');
  String get moreActionsTooltip =>
      _t(zh: '更多操作', zhHant: '更多操作', en: 'More actions');
  String editIssueTitle(int id) => _t(
        zh: '编辑问题 #$id',
        zhHant: '編輯問題 #$id',
        en: 'Edit Issue #$id',
      );
  String get editSectionBasicTitle =>
      _t(zh: '1. 主题与问题描述', zhHant: '1. 主題與問題描述', en: '1. Subject & Description');
  String get editSectionClassifyTitle => _t(
        zh: '2. 状态与工程属性',
        zhHant: '2. 狀態與工程屬性',
        en: '2. Status & Issue Fields',
      );
  String get editSectionAssignTitle => _t(
        zh: '3. 责任指派与计划日程',
        zhHant: '3. 責任指派與計畫日程',
        en: '3. Assignment & Schedule',
      );
  String get editSectionNotesPhotosTitle => _t(
        zh: '4. 更新说明与照片（可选）',
        zhHant: '4. 更新說明與照片（可選）',
        en: '4. Notes & Photos (Optional)',
      );
  String get editNotesFieldLabel =>
      _t(zh: '本次更新说明（写入处理记录）', zhHant: '本次更新說明（寫入處理紀錄）', en: 'Update Notes (Journal)');
  String get editNotesFieldHint => _t(
        zh: '可补充本次修改原因或现场沟通情况（支持语音输入）',
        zhHant: '可補充本次修改原因或現場溝通情況（支援語音輸入）',
        en: 'Optional note describing this update (voice supported)',
      );
  String get editPhotoHint => _t(
        zh: '如拍照或选图，第 1 张可替换所选照片字段，其余将作为附加照片上传。',
        zhHant: '如拍照或選圖，第 1 張可替換所選照片欄位，其餘將作為附加照片上傳。',
        en: 'If photos are added, the 1st can replace the bound photo field and extras attach normally.',
      );
  String get startDateLabel =>
      _t(zh: '开始日期 / Start date', zhHant: '開始日期 / Start date', en: 'Start Date');
  String get selectStartDateHint =>
      _t(zh: '点击选择开始日期（可选）', zhHant: '點擊選擇開始日期（可選）', en: 'Tap to pick start date (optional)');
  String get saveIssueChangesBtn =>
      _t(zh: '保存修改到 Redmine', zhHant: '儲存修改至 Redmine', en: 'Save Changes');
  String get savingIssueChanges =>
      _t(zh: '正在保存修改...', zhHant: '正在儲存修改...', en: 'Saving changes...');
  String issueUpdatedMsg(int id) => _t(
        zh: '问题 #$id 已更新',
        zhHant: '問題 #$id 已更新',
        en: 'Issue #$id updated',
      );
  String get editPermissionDeniedTitle =>
      _t(zh: '无编辑权限', zhHant: '無編輯權限', en: 'Edit Permission Denied');
  String get editPermissionDeniedBody => _t(
        zh: 'Redmine 服务器拒绝了此次修改（HTTP 403）。当前账号在此项目或状态下可能没有编辑该问题的权限。',
        zhHant: 'Redmine 伺服器拒絕了此次修改（HTTP 403）。目前帳號在此專案或狀態下可能沒有編輯該問題的權限。',
        en: 'Redmine rejected this update (HTTP 403). Your account may not have permission to edit this issue.',
      );
  String get editFailedTitle =>
      _t(zh: '保存修改失败', zhHant: '儲存修改失敗', en: 'Failed to Save Changes');
  String get deleteIssueConfirmTitle =>
      _t(zh: '确认删除问题', zhHant: '確認刪除問題', en: 'Delete Issue?');
  String deleteIssueConfirmBody(int id, String subject) => _t(
        zh: '确定要永久删除问题 #$id「$subject」吗？\n\n此操作与 Redmine 网页端删除一致，不可撤销，关联的记录与附件将一并删除。',
        zhHant: '確定要永久刪除問題 #$id「$subject」嗎？\n\n此操作與 Redmine 網頁端刪除一致，無法復原，關聯的紀錄與附件將一併刪除。',
        en: 'Permanently delete issue #$id "$subject"?\n\nThis matches Redmine Web deletion and cannot be undone. All history and attachments will be removed.',
      );
  String get confirmDeleteBtn =>
      _t(zh: '永久删除', zhHant: '永久刪除', en: 'Delete Permanently');
  String get deletingIssueProgress =>
      _t(zh: '正在删除问题...', zhHant: '正在刪除問題...', en: 'Deleting issue...');
  String issueDeletedMsg(int id) => _t(
        zh: '问题 #$id 已删除',
        zhHant: '問題 #$id 已刪除',
        en: 'Issue #$id deleted',
      );
  String get deletePermissionDeniedTitle =>
      _t(zh: '无删除权限', zhHant: '無刪除權限', en: 'Delete Permission Denied');
  String get deletePermissionDeniedBody => _t(
        zh: 'Redmine 服务器拒绝了删除请求（HTTP 403）。当前账号在此项目中没有删除问题的权限。',
        zhHant: 'Redmine 伺服器拒絕了刪除請求（HTTP 403）。目前帳號在此專案中沒有刪除問題的權限。',
        en: 'Redmine rejected the delete request (HTTP 403). Your account does not have permission to delete issues in this project.',
      );
  String get deleteFailedTitle =>
      _t(zh: '删除问题失败', zhHant: '刪除問題失敗', en: 'Failed to Delete Issue');
  String get confirm => _t(zh: '知道了', zhHant: '知道了', en: 'OK');

  // --- Issue Sorting & Search Filter UX ---
  String sortFieldLabel(IssueSortField field) => switch (field) {
        IssueSortField.id => _t(zh: '编号 #ID', zhHant: '編號 #ID', en: 'Issue #ID'),
        IssueSortField.updatedOn =>
          _t(zh: '更新时间', zhHant: '更新時間', en: 'Updated'),
        IssueSortField.createdOn =>
          _t(zh: '创建时间', zhHant: '建立時間', en: 'Created'),
        IssueSortField.dueDate =>
          _t(zh: '计划完成日期', zhHant: '計畫完成日期', en: 'Due Date'),
        IssueSortField.priority =>
          _t(zh: '优先级', zhHant: '優先級', en: 'Priority'),
      };
  String sortByPrefix(String label) =>
      _t(zh: '排序: $label', zhHant: '排序: $label', en: 'Sort: $label');
  String get sortDescLabel => _t(zh: '降序', zhHant: '降冪', en: 'Desc');
  String get sortAscLabel => _t(zh: '升序', zhHant: '升冪', en: 'Asc');
  String get sortFieldTooltip =>
      _t(zh: '选择排序字段', zhHant: '選擇排序欄位', en: 'Sort field');
  String get toggleSortDirectionTooltip =>
      _t(zh: '切换升序/降序', zhHant: '切換升冪/降冪', en: 'Toggle sort direction');
  String get clearSearchTooltip =>
      _t(zh: '清空关键词', zhHant: '清空關鍵字', en: 'Clear keyword');
  String get clearAllFiltersBtn =>
      _t(zh: '清空筛选', zhHant: '清空篩選', en: 'Clear');
  String activeFilterSummary(String summary) =>
      _t(zh: '已筛选: $summary', zhHant: '已篩選: $summary', en: 'Filtered: $summary');
  String matchedIssuesCount(int matched, {required bool hasMore}) => hasMore
      ? _t(
          zh: '已匹配 $matched+ 条',
          zhHant: '已符合 $matched+ 筆',
          en: '$matched+ matched',
        )
      : _t(
          zh: '共匹配 $matched 条',
          zhHant: '共符合 $matched 筆',
          en: '$matched matched',
        );
  String totalIssuesCount(int total) =>
      _t(zh: '共 $total 条', zhHant: '共 $total 筆', en: '$total total');
  String loadMoreSearchMatches(int matched, int scanned, int serverTotal) => _t(
        zh: '继续搜索更多（已匹配 $matched 条，已扫描 $scanned/$serverTotal）',
        zhHant: '繼續搜尋更多（已符合 $matched 筆，已掃描 $scanned/$serverTotal）',
        en: 'Scan more ($matched matched, $scanned/$serverTotal scanned)',
      );

  // === Site Scripts ===
  String get siteScriptRuleRestrictedTooltip => _t(
        zh: '规则限制',
        zhHant: '規則限制',
        en: 'Rule restricted',
      );
  String get siteScriptBlockedTitle => _t(
        zh: '站点规则校验未通过',
        zhHant: '站點規則驗證未通過',
        en: 'Blocked by Site Rule',
      );
  String get siteScriptDraftWarningTitle => _t(
        zh: '站点规则提示',
        zhHant: '站點規則提示',
        en: 'Site Rule Notice',
      );
}

Widget buildLanguageMenuButton(BuildContext context, WidgetRef ref) {
  final s = AppStrings.of(context);
  final current = ref.watch(appSettingsProvider).language;
  return PopupMenuButton<AppLanguage>(
    tooltip: s.languageTooltip,
    icon: const Icon(Icons.language),
    initialValue: current,
    onSelected: (lang) {
      final settings = ref.read(appSettingsProvider);
      ref.read(appSettingsProvider.notifier).update(
            settings.copyWith(language: lang),
          );
    },
    itemBuilder: (_) => [
      for (final opt in AppLanguage.values)
        PopupMenuItem<AppLanguage>(
          value: opt,
          child: Row(
            children: [
              Icon(
                current == opt ? Icons.check : Icons.translate,
                size: 18,
                color: current == opt
                    ? Theme.of(context).colorScheme.primary
                    : const Color(0xFF64748B),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.appLanguageLabel(opt),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
