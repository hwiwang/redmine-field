import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:redmine_field/data/api/redmine_api_client.dart';
import 'package:redmine_field/data/local/app_database.dart';
import 'package:redmine_field/data/models/redmine_models.dart';
import 'package:redmine_field/data/models/site_script_models.dart';
import 'package:redmine_field/services/app_update_service.dart';
import 'package:redmine_field/services/app_updater/platform_launcher.dart';
import 'package:redmine_field/services/site_script/site_script_engine.dart';
import 'package:redmine_field/l10n/app_localizations.dart';
import 'package:redmine_field/main.dart';
import 'package:redmine_field/providers/app_providers.dart';
import 'package:redmine_field/ui/screens/close_issue_sheet.dart';
import 'package:redmine_field/ui/screens/create_issue_screen.dart';
import 'package:redmine_field/ui/screens/help_about_screen.dart';
import 'package:redmine_field/ui/screens/issue_detail_screen.dart';
import 'package:redmine_field/ui/screens/issue_list_screen.dart';
import 'package:redmine_field/ui/screens/my_tasks_screen.dart';
import 'package:redmine_field/ui/screens/outbox_screen.dart';
import 'package:redmine_field/ui/screens/servers_screen.dart';
import 'package:redmine_field/ui/screens/settings_screen.dart';
import 'package:redmine_field/utils/journal_formatter.dart';
import 'package:redmine_field/utils/redmine_validation_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _WidgetStubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _WidgetStubAdapter(this.handler);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);
}

class _InMemoryAppDatabase extends AppDatabase {
  final List<ServerConnection> _servers = [];
  final Map<String, LearnedRequiredFields> _learnedRequired = {};
  final Map<String, ProjectFormSchema> _formSchemas = {};
  final Map<String, RedmineMetadata> _metadataCache = {};
  final List<OutboxDraft> _drafts = [];
  final Map<String, Uint8List> _blobs = {};

  @override
  Future<List<ServerConnection>> listServers() async => List.of(_servers);

  @override
  Future<void> upsertServer(ServerConnection server) async {
    if (server.isDefault) {
      for (var i = 0; i < _servers.length; i++) {
        _servers[i] = _servers[i].copyWith(isDefault: false);
      }
    }
    final idx = _servers.indexWhere((s) => s.id == server.id);
    if (idx >= 0) {
      _servers[idx] = server;
    } else {
      _servers.add(server);
    }
  }

  @override
  Future<void> updateServerLastProject(String serverId, int? projectId) async {}

  final Map<String, Map<String, dynamic>> _fieldDefaults = {};

  @override
  Future<void> saveFieldDefaults(
    String serverId,
    int projectId,
    Map<String, dynamic> defaults,
  ) async {
    _fieldDefaults['$serverId::$projectId'] = Map<String, dynamic>.from(defaults);
  }

  @override
  Future<Map<String, dynamic>> loadFieldDefaults(
    String serverId,
    int projectId,
  ) async =>
      Map<String, dynamic>.from(_fieldDefaults['$serverId::$projectId'] ?? const {});

  @override
  Future<LearnedRequiredFields> loadLearnedRequiredFields(
    String serverId,
    int projectId,
    int? trackerId,
  ) async {
    return _learnedRequired['$serverId::$projectId::${trackerId ?? 0}'] ??
        const LearnedRequiredFields();
  }

  @override
  Future<void> saveLearnedRequiredFields(
    String serverId,
    int projectId,
    int? trackerId,
    LearnedRequiredFields learned,
  ) async {
    _learnedRequired['$serverId::$projectId::${trackerId ?? 0}'] = learned;
  }

  @override
  Future<void> clearAllLearnedRequiredFields() async {
    _learnedRequired.clear();
  }

  @override
  Future<ProjectFormSchema?> loadProjectFormSchema(
    String serverId,
    int projectId,
    int? trackerId,
  ) async {
    return _formSchemas['$serverId::$projectId::${trackerId ?? 0}'];
  }

  @override
  Future<void> saveProjectFormSchema(
    String serverId,
    int projectId,
    int? trackerId,
    ProjectFormSchema schema,
  ) async {
    _formSchemas['$serverId::$projectId::${trackerId ?? 0}'] = schema;
  }

  @override
  Future<void> saveMetadataCache(String serverId, RedmineMetadata meta) async {
    _metadataCache[serverId] = meta;
  }

  @override
  Future<RedmineMetadata?> loadMetadataCache(String serverId) async =>
      _metadataCache[serverId];

  final Map<String, List<RedmineIssue>> _issuesCache = {};

  @override
  Future<void> saveIssuesCache(
    String cacheKey,
    String serverId,
    List<RedmineIssue> issues,
  ) async {
    _issuesCache[cacheKey] = List.of(issues);
  }

  @override
  Future<List<RedmineIssue>> loadIssuesCache(String cacheKey) async =>
      List.of(_issuesCache[cacheKey] ?? const []);

  @override
  Future<List<OutboxDraft>> listOutboxDrafts({String? serverId}) async {
    final list = List.of(_drafts)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Future<void> upsertOutboxDraft(OutboxDraft draft) async {
    _drafts.removeWhere((d) => d.id == draft.id);
    _drafts.add(draft);
  }

  @override
  Future<void> deleteOutboxDraft(String id) async {
    _drafts.removeWhere((d) => d.id == id);
  }

  @override
  Future<void> saveBlob(String blobKey, Uint8List bytes) async {
    _blobs[blobKey] = Uint8List.fromList(bytes);
  }

  @override
  Future<Uint8List?> loadBlob(String blobKey) async => _blobs[blobKey];

  @override
  Future<bool> blobExists(String blobKey) async => _blobs.containsKey(blobKey);

  @override
  Future<void> deleteBlob(String blobKey) async {
    _blobs.remove(blobKey);
  }

  final Map<String, List<SiteScript>> _siteScripts = {};

  @override
  Future<void> replaceSiteScripts(
    String serverId,
    int projectId,
    List<SiteScript> scripts,
  ) async {
    _siteScripts['$serverId::$projectId'] = List<SiteScript>.of(scripts);
  }

  @override
  Future<List<SiteScript>> loadSiteScripts(
    String serverId,
    int projectId,
  ) async =>
      List<SiteScript>.of(_siteScripts['$serverId::$projectId'] ?? const []);

  @override
  Future<void> clearSiteScriptsForServer(String serverId) async {
    _siteScripts.removeWhere((k, _) => k.startsWith('$serverId::'));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const sampleMeta = RedmineMetadata(
    projects: [
      RedmineProject(
        id: 1,
        identifier: 'shssbr',
        name: 'Punch (shssbr)',
        issueCustomFieldIds: [6, 7, 8, 9],
      ),
    ],
    trackers: [RedmineTracker(id: 1, name: 'FWD Punch')],
    statuses: [
      RedmineStatus(id: 1, name: 'New', isClosed: false),
      RedmineStatus(id: 3, name: 'Completed', isClosed: false),
      RedmineStatus(id: 5, name: 'Closed', isClosed: true),
    ],
    priorities: [
      RedminePriority(id: 3, name: 'C', isDefault: true),
      RedminePriority(id: 4, name: 'B'),
    ],
    customFields: [
      RedmineCustomFieldDef(
        id: 6,
        name: 'Unit',
        fieldFormat: 'list',
        possibleValues: [
          RedmineCustomFieldPossibleValue(
            value: '5401区域MCC',
            label: '5401区域MCC',
          ),
        ],
      ),
      RedmineCustomFieldDef(
        id: 7,
        name: 'As-found picture',
        fieldFormat: 'attachment',
      ),
      RedmineCustomFieldDef(
        id: 8,
        name: 'Closed picture',
        fieldFormat: 'attachment',
      ),
      RedmineCustomFieldDef(
        id: 9,
        name: 'Discipline',
        fieldFormat: 'list',
        possibleValues: [
          RedmineCustomFieldPossibleValue(value: 'EL', label: 'EL'),
        ],
      ),
    ],
  );

  testWidgets(
      'CreateIssueScreen renders camera buttons, voice fields, and dynamic custom fields',
      (tester) async {
    final db = _InMemoryAppDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CreateIssueScreen(metadata: sampleMeta, initialProjectId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('直接拍照'), findsOneWidget);
    expect(find.text('相册选图'), findsOneWidget);
    expect(find.byIcon(Icons.mic), findsNWidgets(2));
    expect(find.text('1. 现场缺失拍照 (As-found picture)'), findsOneWidget);
    expect(find.text('As-found picture (cf_7)'), findsOneWidget);

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Unit'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('Unit'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Discipline'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('Discipline'), findsOneWidget);
  });

  testWidgets(
      'CloseIssueSheet defaults target status to Completed and binds Closed picture',
      (tester) async {
    final db = _InMemoryAppDatabase();
    const issue = RedmineIssue(
      id: 901,
      project: RedmineIdName(id: 1, name: 'Punch (shssbr)'),
      tracker: RedmineIdName(id: 1, name: 'FWD Punch'),
      status: RedmineStatus(id: 1, name: 'New'),
      priority: RedmineIdName(id: 3, name: 'C'),
      author: RedmineIdName(id: 1, name: 'Tester'),
      subject: '前后双门未安装门禁',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CloseIssueSheet(issue: issue, metadata: sampleMeta),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('拍照闭环 #901'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('1. 整改完成照片 (Closed picture)'), findsOneWidget);
    expect(find.text('Closed picture (cf_8)'), findsOneWidget);
    expect(find.byIcon(Icons.mic), findsOneWidget);
  });

  testWidgets(
      'ServersScreen shows generic public onboarding with zero internal URLs or keys',
      (tester) async {
    final db = _InMemoryAppDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: ServersScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('欢迎使用 Redmine 现场巡检客户端'), findsOneWidget);
    expect(find.text('添加 Redmine 服务器'), findsOneWidget);
    expect(find.text('使用帮助与 API Key 获取说明'), findsOneWidget);
    expect(find.text('SHSSBR Redmine'), findsNothing);
    expect(find.text('Pigoc Redmine'), findsNothing);
  });

  testWidgets(
      'ServersScreen saves new server with empty display name by auto-deriving name from URL',
      (tester) async {
    final db = _InMemoryAppDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: ServersScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('新增服务器'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Redmine 地址 (URL)'),
      'https://redmine.example.com/punch',
    );

    // 账号密码 is on the left and selected by default without tapping it
    final basicRect = tester.getRect(find.text('账号密码'));
    final apiKeyRect = tester.getRect(find.text('API Key'));
    expect(basicRect.left, lessThan(apiKeyRect.left));
    expect(find.widgetWithText(TextFormField, '用户名'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '密码'), findsOneWidget);

    // Switching to API Key works and switching back preserves basic fields
    await tester.tap(find.text('API Key'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, '个人 API Key'), findsOneWidget);

    await tester.tap(find.text('账号密码'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, '用户名'),
      'inspector01',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, '密码'),
      'secret-pass',
    );

    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final saved = await db.listServers();
    expect(saved, hasLength(1));
    expect(saved.single.name, 'PUNCH');
    expect(saved.single.baseUrl, 'https://redmine.example.com/punch');
    expect(saved.single.authType, ServerAuthType.basic);
    expect(find.text('PUNCH'), findsOneWidget);
  });

  testWidgets(
      'HelpAboutScreen at 360x780 renders quick guide, FAQ, developer info, and licenses cleanly',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(
      const MaterialApp(
        home: HelpAboutScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('使用帮助'), findsOneWidget);
    expect(find.text('快速上手指南'), findsOneWidget);

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('常见问题（FAQ）'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('常见问题（FAQ）'), findsOneWidget);
    expect(
      find.text('为什么必须在 Redmine 服务器开启 REST API？账号密码登录也需要吗？'),
      findsOneWidget,
    );

    await tester.scrollUntilVisible(
      find.text('查看开源软件许可'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('开发者信息'), findsOneWidget);
    expect(find.text('wanghui@ctci.com'), findsOneWidget);
    expect(find.text(kGithubRepoUrl), findsOneWidget);
    expect(find.text('v1.0.9 (Build 10)'), findsOneWidget);
    expect(find.text('隐私与数据安全声明'), findsOneWidget);
    expect(find.text('检查更新'), findsOneWidget);
    expect(find.text('查看开源软件许可'), findsOneWidget);

    final licenseRect = tester.getRect(find.text('查看开源软件许可'));
    final updateRect = tester.getRect(find.text('检查更新'));
    expect(licenseRect.left, lessThan(updateRect.left));
    expect((licenseRect.center.dy - updateRect.center.dy).abs(), lessThan(4));
  });

  testWidgets(
      'CreateIssueScreen at 360x780 renders unified Steps 1-4 and bottom buttons with zero overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: CreateIssueScreen(metadata: sampleMeta, initialProjectId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1. 现场缺失拍照 (As-found picture)'), findsOneWidget);
    expect(find.text('2. 问题描述与整改方案'), findsOneWidget);

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('3. 问题分类与工程属性'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('3. 问题分类与工程属性'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('4. 指派工程师与计划完成日期'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('4. 指派工程师与计划完成日期'), findsOneWidget);
    expect(find.text('指派给 / 责任工程师'), findsOneWidget);
    expect(find.text('计划完成日期 / Due Date'), findsOneWidget);
    expect(find.text('+7天'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('存草稿箱'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('存草稿箱'), findsOneWidget);
    expect(find.text('提交到 Redmine'), findsOneWidget);
  });

  testWidgets(
      'SettingsScreen at 360x780 switches to cloud ASR mode with zero layout overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('云端转写 API'),
      200,
      scrollable: mainScrollable,
    );
    await tester.tap(find.text('云端转写 API'));
    await tester.pumpAndSettle();

    expect(find.text('转写接口协议'), findsOneWidget);
    expect(find.text('OpenAI Whisper 兼容 (OpenAI/硅基流动)'), findsOneWidget);
    expect(find.text('表单联动规则'), findsNothing);
    expect(find.text('表单联动与自动填充规则'), findsNothing);
  });

  testWidgets(
      'IssueDetailScreen renders localized journal details alongside notes and filter tabs',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    const issue = RedmineIssue(
      id: 950,
      project: RedmineIdName(id: 1, name: 'Punch (shssbr)'),
      tracker: RedmineIdName(id: 1, name: 'FWD Punch'),
      status: RedmineStatus(id: 3, name: 'Completed'),
      priority: RedmineIdName(id: 4, name: 'B'),
      author: RedmineIdName(id: 1, name: 'HOU Xijun 侯玺君'),
      assignedTo: RedmineIdName(id: 18, name: 'FENG Haitao 冯海涛'),
      subject: '现场门禁整改',
      journals: [
        RedmineJournal(
          id: 1,
          user: 'HOU Xijun 侯玺君',
          createdOn: '2025-11-07T06:42:00Z',
          details: [
            RedmineJournalDetail(
              property: 'attr',
              name: 'due_date',
              newValue: '2025-11-15',
            ),
            RedmineJournalDetail(
              property: 'attr',
              name: 'assigned_to_id',
              newValue: '18',
            ),
          ],
        ),
        RedmineJournal(
          id: 2,
          user: '徐 楠',
          createdOn: '2025-11-12T07:21:00Z',
          notes: '已现场安装调试完成',
          details: [
            RedmineJournalDetail(
              property: 'attr',
              name: 'status_id',
              oldValue: '1',
              newValue: '3',
            ),
            RedmineJournalDetail(
              property: 'cf',
              name: '8',
              oldValue: '',
              newValue: '12002',
            ),
            RedmineJournalDetail(
              property: 'attachment',
              name: '12005',
              newValue: 'default (45).jpg',
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          home: IssueDetailScreen(initialIssue: issue, metadata: sampleMeta),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('处理记录 / Journals'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('历史记录'), findsOneWidget);
    expect(find.text('说明'), findsOneWidget);
    expect(find.text('更改属性'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('已现场安装调试完成'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('已现场安装调试完成'), findsOneWidget);
    expect(find.textContaining('计划完成日期 被设置为 2025-11-15'), findsOneWidget);
    expect(find.textContaining('指派给 被设置为 FENG Haitao 冯海涛'), findsOneWidget);
    expect(find.textContaining('状态 从 New 变更为 Completed'), findsOneWidget);
    expect(find.textContaining('Closed picture 已更新'), findsOneWidget);
    expect(find.textContaining('文件 default (45).jpg 已添加'), findsOneWidget);

    // Switching to 说明 hides attribute-only journal #1 while keeping note #2
    await tester.scrollUntilVisible(
      find.text('说明'),
      -200,
      scrollable: mainScrollable,
    );
    await tester.tap(find.text('说明'));
    await tester.pumpAndSettle();
    expect(find.textContaining('计划完成日期'), findsNothing);
    expect(find.text('已现场安装调试完成'), findsOneWidget);
  });

  testWidgets(
      'CreateIssueScreen blocks submit before upload when required Unit list CF is empty and warns on draft save',
      (tester) async {
    final db = _InMemoryAppDatabase();
    var submitOrUploadCalled = false;
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path.contains('/memberships.json')) {
        return ResponseBody.fromString(
          jsonEncode({'memberships': [], 'total_count': 0}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/uploads.json' ||
          (opts.path == '/issues.json' && opts.method == 'POST')) {
        submitOrUploadCalled = true;
      }
      return ResponseBody.fromString('{}', 500);
    });
    final client = RedmineApiClient(
      const ServerConnection(
        id: 's1',
        name: 'Test',
        baseUrl: 'https://example.test',
        apiKey: 'dummy',
      ),
      dioOverride: dio,
    );

    const requiredUnitMeta = RedmineMetadata(
      projects: [
        RedmineProject(
          id: 1,
          identifier: 'shssbr',
          name: 'Punch (shssbr)',
          issueCustomFieldIds: [6],
        ),
      ],
      trackers: [RedmineTracker(id: 1, name: 'FWD Punch')],
      statuses: [RedmineStatus(id: 1, name: 'New')],
      priorities: [RedminePriority(id: 3, name: 'C', isDefault: true)],
      customFields: [
        RedmineCustomFieldDef(
          id: 6,
          name: 'Unit',
          fieldFormat: 'list',
          isRequired: true,
          possibleValues: [
            RedmineCustomFieldPossibleValue(
              value: '5401区域MCC',
              label: '5401区域MCC',
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(client),
        ],
        child: const MaterialApp(
          home: CreateIssueScreen(
            metadata: requiredUnitMeta,
            initialProjectId: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, '问题主题 *'),
      '配电柜缺门锁',
    );

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('提交到 Redmine'),
      200,
      scrollable: mainScrollable,
    );
    await tester.tap(find.text('提交到 Redmine'));
    await tester.pumpAndSettle();

    expect(submitOrUploadCalled, isFalse);
    expect(find.text('请选择 Unit'), findsWidgets);
    expect(find.textContaining('请先完善以下必填项'), findsOneWidget);

    ScaffoldMessenger.of(tester.element(find.text('存草稿箱')))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();

    await tester.tap(find.text('存草稿箱'));
    await tester.pumpAndSettle();
    expect(find.text('存在未填的必填项'), findsOneWidget);
    await tester.tap(find.text('返回补充'));
    await tester.pumpAndSettle();
    expect(find.text('存在未填的必填项'), findsNothing);
  });

  testWidgets(
      'CreateIssueScreen handles HTTP 422 with validation dialog (not weak signal) and learns required Unit',
      (tester) async {
    final db = _InMemoryAppDatabase();
    await db.upsertServer(
      const ServerConnection(
        id: 's1',
        name: 'Test',
        baseUrl: 'https://example.test',
        apiKey: 'dummy',
        isDefault: true,
      ),
    );

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path.contains('/memberships.json')) {
        return ResponseBody.fromString(
          jsonEncode({'memberships': [], 'total_count': 0}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues.json' && opts.method == 'POST') {
        return ResponseBody.fromString(
          jsonEncode({
            'errors': ['Unit 不能为空字符'],
          }),
          422,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });
    final client = RedmineApiClient(
      const ServerConnection(
        id: 's1',
        name: 'Test',
        baseUrl: 'https://example.test',
        apiKey: 'dummy',
      ),
      dioOverride: dio,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(client),
        ],
        child: const MaterialApp(
          home: CreateIssueScreen(
            metadata: sampleMeta,
            initialProjectId: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, '问题主题 *'),
      '配电柜缺标签',
    );

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('提交到 Redmine'),
      200,
      scrollable: mainScrollable,
    );
    await tester.tap(find.text('提交到 Redmine'));
    await tester.pumpAndSettle();

    expect(find.text('表单校验未通过'), findsOneWidget);
    expect(find.textContaining('Unit 不能为空字符'), findsOneWidget);
    expect(find.text('提交失败 / 信号较弱'), findsNothing);

    await tester.tap(find.text('返回修改'));
    await tester.pumpAndSettle();

    final learned = await db.loadLearnedRequiredFields('s1', 1, 1);
    expect(learned.customFieldIds, contains(6));
  });

  testWidgets(
      'App switches live between zh-Hans, zh-Hant, and English from ServersScreen & SettingsScreen at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const RedmineFieldApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Redmine 服务器管理'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.language));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English').last);
    await tester.pumpAndSettle();

    expect(find.text('Redmine Servers'), findsOneWidget);
    expect(find.text('Welcome to Redmine Field'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.language));
    await tester.pumpAndSettle();
    await tester.tap(find.text('繁體中文').last);
    await tester.pumpAndSettle();

    expect(find.text('Redmine 伺服器管理'), findsOneWidget);
  });

  testWidgets(
      'SettingsScreen displays UI language & Cloud ASR language selectors cleanly in English at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const MaterialApp(
          locale: Locale('en'),
          supportedLocales: kSupportedAppLocales,
          localizationsDelegates: AppStrings.localizationsDelegates,
          home: SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1. Display Language'), findsOneWidget);
    expect(find.text('Interface Language'), findsOneWidget);

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Cloud ASR'),
      200,
      scrollable: mainScrollable,
    );
    await tester.tap(find.text('Cloud ASR'));
    await tester.pumpAndSettle();

    expect(find.text('Cloud Transcription Language'), findsOneWidget);
  });

  testWidgets(
      'HelpAboutScreen renders cleanly in English at 360x780 with developer email',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('en'),
        supportedLocales: kSupportedAppLocales,
        localizationsDelegates: AppStrings.localizationsDelegates,
        home: HelpAboutScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Help & About'), findsOneWidget);
    expect(find.text('Quick Start Guide'), findsOneWidget);

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Open Source Licenses'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('wanghui@ctci.com'), findsOneWidget);
    expect(find.text(kGithubRepoUrl), findsOneWidget);
    expect(find.text('Check for Updates'), findsOneWidget);
    expect(find.text('Open Source Licenses'), findsOneWidget);
  });

  testWidgets(
      'Non-admin CreateIssueScreen loads HTML form schema to restore required Unit/Contractor dropdowns',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    const server = ServerConnection(
      id: 'srv-nonadmin',
      name: 'NonAdmin',
      baseUrl: 'https://example.test',
      apiKey: 'user_key',
      isDefault: true,
    );
    await db.upsertServer(server);

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path == '/projects/2/issues/new') {
        return ResponseBody.fromString(
          '''
          <form id="issue-form">
            <label for="issue_custom_field_values_6">Unit<span class="required"> *</span></label>
            <select id="issue_custom_field_values_6" name="issue[custom_field_values][6]">
              <option value=""></option>
              <option value="U100">U100</option>
              <option value="U200">U200</option>
            </select>
            <label for="issue_custom_field_values_11">Contractor<span class="required"> *</span></label>
            <select id="issue_custom_field_values_11" name="issue[custom_field_values][11]">
              <option value=""></option>
              <option value="CTCI">CTCI</option>
            </select>
          </form>
          ''',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html']
          },
        );
      }
      return ResponseBody.fromString(
        jsonEncode({'memberships': []}),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json']
        },
      );
    });
    final fakeClient = RedmineApiClient(server, dioOverride: dio);

    // Simulates non-admin metadata where /custom_fields.json returned 403
    const nonAdminMeta = RedmineMetadata(
      projects: [
        RedmineProject(
          id: 2,
          identifier: 'hse',
          name: 'HSE Finding',
          issueCustomFieldIds: [6, 11],
        ),
      ],
      trackers: [RedmineTracker(id: 4, name: 'Finding')],
      priorities: [RedminePriority(id: 2, name: 'D', isDefault: true)],
      customFields: [
        RedmineCustomFieldDef(id: 6, name: 'Unit', fieldFormat: 'string'),
        RedmineCustomFieldDef(id: 11, name: 'Contractor', fieldFormat: 'string'),
      ],
      hasAuthoritativeCustomFields: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(fakeClient),
        ],
        child: const MaterialApp(
          home: CreateIssueScreen(
            metadata: nonAdminMeta,
            initialProjectId: 2,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Contractor *'),
      200,
      scrollable: mainScrollable,
    );
    expect(find.text('Unit *'), findsOneWidget);
    expect(find.text('Contractor *'), findsOneWidget);

    await tester.tap(find.text('请选择 Unit'));
    await tester.pumpAndSettle();
    expect(find.text('U100'), findsOneWidget);
    expect(find.text('U200'), findsOneWidget);

    await tester.tap(find.text('U200'));
    await tester.pumpAndSettle();
    expect(find.text('U200'), findsOneWidget);
  });

  testWidgets(
      'OutboxScreen edits create & close drafts in place without overflow at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    const server = ServerConnection(
      id: 'srv-1',
      name: 'Test',
      baseUrl: 'https://example.test',
      apiKey: 'k',
      isDefault: true,
    );
    await db.upsertServer(server);
    await db.saveMetadataCache('srv-1', sampleMeta);

    final now = DateTime(2026, 12, 12, 10, 0);
    await db.upsertOutboxDraft(
      OutboxDraft(
        id: 'draft-create-1',
        serverId: 'srv-1',
        type: OutboxDraftType.create,
        projectId: 1,
        projectName: 'Punch (shssbr)',
        summary: '溶剂灌区小平台二层 验收挂绿牌',
        payload: {
          'project_id': 1,
          'tracker_id': 1,
          'priority_id': 3,
          'subject': '溶剂灌区小平台二层 验收挂绿牌',
          'custom_fields': [
            {'id': 6, 'value': '5401区域MCC'},
          ],
        },
        status: OutboxStatus.failed,
        errorMessage:
            'DioException [bad response]: This exception was thrown because the response has a status code of 422',
        createdAt: now,
        updatedAt: now,
      ),
    );
    await db.upsertOutboxDraft(
      OutboxDraft(
        id: 'draft-close-1',
        serverId: 'srv-1',
        type: OutboxDraftType.close,
        issueId: 901,
        projectId: 1,
        projectName: 'Punch (shssbr)',
        summary: '闭环 #901: 护栏缺失',
        payload: {
          'status_id': 3,
          'notes': '旧备注',
        },
        createdAt: now.subtract(const Duration(minutes: 5)),
        updatedAt: now.subtract(const Duration(minutes: 5)),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(
          home: OutboxScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('离线草稿箱 (2)'), findsOneWidget);
    expect(find.text('编辑'), findsNWidgets(2));
    // Old raw Dio 422 dump is rendered cleanly
    expect(find.textContaining('DioException [bad response]'), findsNothing);

    // 1. Edit create draft
    await tester.tap(find.text('编辑').first);
    await tester.pumpAndSettle();

    expect(find.text('编辑离线草稿'), findsOneWidget);
    expect(find.text('溶剂灌区小平台二层 验收挂绿牌'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, '溶剂灌区小平台二层 验收挂绿牌'),
      '溶剂灌区小平台二层 已补填Unit',
    );
    final createScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('保存修改'),
      250,
      scrollable: createScroll,
    );
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();

    final afterCreateEdit = await db.listOutboxDrafts();
    expect(afterCreateEdit, hasLength(2));
    final updatedCreate =
        afterCreateEdit.firstWhere((d) => d.id == 'draft-create-1');
    expect(updatedCreate.summary, '溶剂灌区小平台二层 已补填Unit');
    expect(updatedCreate.errorMessage, isNull);
    expect(updatedCreate.status, OutboxStatus.pending);

    // 2. Edit close draft (note: OutboxScreen SnackBar may still be visible, clear it first)
    ScaffoldMessenger.of(tester.element(find.byType(OutboxScreen)))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑').last);
    await tester.pumpAndSettle();

    expect(find.text('编辑闭环草稿 #901'), findsOneWidget);
    final closeScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('旧备注'),
      200,
      scrollable: closeScroll,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, '旧备注'),
      '护栏已补装完成，请复核',
    );
    await tester.scrollUntilVisible(
      find.text('保存修改'),
      250,
      scrollable: closeScroll,
    );
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();

    final afterCloseEdit = await db.listOutboxDrafts();
    final updatedClose =
        afterCloseEdit.firstWhere((d) => d.id == 'draft-close-1');
    expect(updatedClose.payload['notes'], '护栏已补装完成，请复核');
    expect(updatedClose.payload['status_id'], 3);
  });

  testWidgets(
      'MyTasksScreen renders web-aligned summary table and switches list on cell tap at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    const server = ServerConnection(
      id: 'srv-tasks',
      name: 'Test',
      baseUrl: 'https://example.test',
      apiKey: 'k',
      isDefault: true,
    );
    await db.upsertServer(server);

    Map<String, dynamic> makeIssueJson(int id, String subject, String statusName, {bool isClosed = false}) => {
          'id': id,
          'project': {'id': 1, 'name': 'Punch (shssbr)'},
          'tracker': {'id': 1, 'name': 'FWD Punch'},
          'status': {'id': isClosed ? 5 : 1, 'name': statusName, 'is_closed': isClosed},
          'priority': {'id': 3, 'name': 'C'},
          'author': {'id': 18, 'name': 'Wang Hui'},
          'assigned_to': {'id': 18, 'name': 'Wang Hui'},
          'subject': subject,
          'due_date': '2026-12-20',
          'custom_fields': [],
          'attachments': [],
        };

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path == '/issues.json') {
        final assigned = opts.queryParameters['assigned_to_id'];
        final author = opts.queryParameters['author_id'];
        final status = opts.queryParameters['status_id'];
        final limit = opts.queryParameters['limit'];

        if (limit == 1) {
          var total = 0;
          if (assigned == '18' && status == 'open') total = 2;
          if (assigned == '18' && status == 'closed') total = 1;
          if (author == '18' && status == 'open') total = 1;
          if (author == '18' && status == 'closed') total = 3;
          return ResponseBody.fromString(
            jsonEncode({'issues': [], 'total_count': total, 'offset': 0, 'limit': 1}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json']
            },
          );
        }

        if (assigned == '18' && status == 'open') {
          return ResponseBody.fromString(
            jsonEncode({
              'issues': [
                makeIssueJson(101, '指派给我-待处理阀兰渗漏', 'New'),
                makeIssueJson(102, '指派给我-脚手架未挂牌', 'In Progress'),
              ],
              'total_count': 2,
              'offset': 0,
              'limit': 25,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json']
            },
          );
        }

        if (author == '18' && status == 'closed') {
          return ResponseBody.fromString(
            jsonEncode({
              'issues': [
                makeIssueJson(205, '我提出的-已闭环配电箱门禁', 'Closed', isClosed: true),
              ],
              'total_count': 3,
              'offset': 0,
              'limit': 25,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json']
            },
          );
        }

        return ResponseBody.fromString(
          jsonEncode({'issues': [], 'total_count': 0, 'offset': 0, 'limit': 25}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    final fakeClient = RedmineApiClient(server, dioOverride: dio);
    final metaWithUser = RedmineMetadata(
      user: const RedmineUser(id: 18, login: 'wanghui', name: 'Wang Hui'),
      projects: sampleMeta.projects,
      trackers: sampleMeta.trackers,
      statuses: sampleMeta.statuses,
      priorities: sampleMeta.priorities,
      customFields: sampleMeta.customFields,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(fakeClient),
        ],
        child: MaterialApp(
          home: MyTasksScreen(metadata: metaWithUser),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('我的任务'), findsOneWidget);
    expect(find.text('问题'), findsOneWidget);
    expect(find.text('打开'), findsOneWidget);
    expect(find.text('已关闭'), findsOneWidget);
    expect(find.text('合计'), findsOneWidget);
    expect(find.text('被指派的问题'), findsOneWidget);
    expect(find.text('已报告的问题'), findsOneWidget);

    // Default active view: Assigned · Open
    expect(find.text('被指派的问题 · 打开（共 2 条）'), findsOneWidget);
    expect(find.text('指派给我-待处理阀兰渗漏'), findsOneWidget);
    expect(find.text('指派给我-脚手架未挂牌'), findsOneWidget);

    // Tap Reported · Closed cell -> switches list to author_id=18 & status_id=closed
    await tester.tap(find.byKey(const ValueKey('my_tasks_reported_closed')));
    await tester.pumpAndSettle();

    expect(find.text('已报告的问题 · 已关闭（共 3 条）'), findsOneWidget);
    expect(find.text('我提出的-已闭环配电箱门禁'), findsOneWidget);
  });

  testWidgets(
      'MyTasksScreen applies local sort fallback and displays updated time chip when server ignores sort',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final db = _InMemoryAppDatabase();
    const server = ServerConnection(
      id: 's-mytasks-sort',
      name: 'Test',
      baseUrl: 'https://example.test',
      apiKey: 'secret',
    );
    const metaWithUser = RedmineMetadata(
      user: RedmineUser(id: 18, login: 'bob', name: 'Bob'),
      projects: [
        RedmineProject(
          id: 2,
          identifier: 'hse',
          name: 'HSE Finding',
          trackers: [RedmineIdName(id: 1, name: 'Finding')],
        ),
      ],
      trackers: [RedmineTracker(id: 1, name: 'Finding')],
      statuses: [RedmineStatus(id: 1, name: 'New')],
      priorities: [RedminePriority(id: 2, name: 'D', isDefault: true)],
      customFields: [],
    );

    final recordedSorts = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path == '/issues.json') {
        final limit = (opts.queryParameters['limit'] as num?)?.toInt() ?? 25;
        if (limit == 1) {
          return ResponseBody.fromString(
            jsonEncode({'issues': [], 'total_count': 3}),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }
        recordedSorts.add(opts.queryParameters['sort']?.toString() ?? '');
        // Simulate a server that ignores `sort` and always returns #1031, #1027, #1026
        return ResponseBody.fromString(
          jsonEncode({
            'issues': [
              {
                'id': 1031,
                'project': {'id': 2, 'name': 'HSE Finding'},
                'tracker': {'id': 1, 'name': 'Finding'},
                'status': {'id': 1, 'name': 'New'},
                'priority': {'id': 2, 'name': 'D'},
                'author': {'id': 18, 'name': 'Bob'},
                'subject': '成品仓库西侧卫生垃圾清理',
                'created_on': '2026-12-17T08:00:00Z',
                'updated_on': '2026-12-17T08:00:00Z',
                'custom_fields': [],
                'attachments': [],
              },
              {
                'id': 1027,
                'project': {'id': 2, 'name': 'HSE Finding'},
                'tracker': {'id': 1, 'name': 'Finding'},
                'status': {'id': 1, 'name': 'New'},
                'priority': {'id': 2, 'name': 'D'},
                'author': {'id': 18, 'name': 'Bob'},
                'subject': '冷冻区内垃圾清理',
                'created_on': '2026-12-17T06:00:00Z',
                'updated_on': '2026-12-17T15:35:00Z',
                'custom_fields': [],
                'attachments': [],
              },
              {
                'id': 1026,
                'project': {'id': 2, 'name': 'HSE Finding'},
                'tracker': {'id': 1, 'name': 'Finding'},
                'status': {'id': 1, 'name': 'New'},
                'priority': {'id': 2, 'name': 'D'},
                'author': {'id': 18, 'name': 'Bob'},
                'subject': '纯化区东侧垃圾清理',
                'created_on': '2026-12-17T05:00:00Z',
                'updated_on': '2026-12-17T05:00:00Z',
                'custom_fields': [],
                'attachments': [],
              },
            ],
            'total_count': 3,
            'offset': 0,
            'limit': 25,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            RedmineApiClient(server, dioOverride: dio),
          ),
        ],
        child: const MaterialApp(
          home: MyTasksScreen(metadata: metaWithUser),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Defaults to updatedOn:desc without tapping sort menu -> #1027 is above #1031
    expect(recordedSorts.last, 'updated_on:desc');
    expect(find.text('排序: 更新时间'), findsOneWidget);
    expect(find.textContaining('更新: '), findsAtLeastNWidgets(2));
    expect(
      tester.getTopLeft(find.text('#1027')).dy,
      lessThan(tester.getTopLeft(find.text('#1031')).dy),
    );

    // Toggle to ascending -> sends `updated_on` (no :asc) and #1026 moves above #1031
    await tester.tap(find.byKey(const ValueKey('my_tasks_sort_dir_btn')));
    await tester.pumpAndSettle();

    expect(recordedSorts.last, 'updated_on');
    expect(find.textContaining('更新: '), findsAtLeastNWidgets(2));
    expect(
      tester.getTopLeft(find.text('#1026')).dy,
      lessThan(tester.getTopLeft(find.text('#1031')).dy),
    );
    await tester.scrollUntilVisible(
      find.text('#1027'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('#1027'), findsOneWidget);

    // Switch sort field to 编号 #ID -> sends `id`
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('my_tasks_sort_field_btn')),
      -150,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('my_tasks_sort_field_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编号 #ID').last);
    await tester.pumpAndSettle();
    expect(recordedSorts.last, 'id');
  });

  testWidgets(
      'MyTasksScreen displays created, planned, and updated dates on every card and filters both summary and list by date range',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearLocalesTestValue();
    });

    final recordedSummaryQueries = <Map<String, dynamic>>[];
    final recordedIssueQueries = <Map<String, dynamic>>[];

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path == '/issues.json') {
        final limit = opts.queryParameters['limit'];
        if (limit == 1) {
          recordedSummaryQueries.add(Map<String, dynamic>.from(opts.queryParameters));
          final isFiltered =
              opts.queryParameters.containsKey('created_on') ||
              opts.queryParameters.containsKey('updated_on') ||
              opts.queryParameters.containsKey('due_date');
          final assigned = opts.queryParameters['assigned_to_id'];
          final status = opts.queryParameters['status_id'];
          var count = 0;
          if (assigned == '18' && status == 'open') {
            count = isFiltered ? 1 : 2;
          } else if (assigned == '18' && status == 'closed') {
            count = isFiltered ? 0 : 4;
          }
          return ResponseBody.fromString(
            jsonEncode({
              'issues': [],
              'total_count': count,
              'offset': 0,
              'limit': 1,
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        }

        recordedIssueQueries.add(Map<String, dynamic>.from(opts.queryParameters));
        final hasFilter =
            opts.queryParameters.containsKey('created_on') ||
            opts.queryParameters.containsKey('updated_on') ||
            opts.queryParameters.containsKey('due_date');
        final allIssues = [
          {
            'id': 17857,
            'project': {'id': 2, 'name': 'CTCI'},
            'tracker': {'id': 1, 'name': 'Punch after FWD'},
            'status': {'id': 1, 'name': 'Completed'},
            'priority': {'id': 2, 'name': 'D'},
            'author': {'id': 18, 'name': 'WANG Hui'},
            'assigned_to': {'id': 18, 'name': 'WANG Hui'},
            'subject': '测试一下',
            'due_date': '2026-12-27',
            'created_on': '2026-12-13T04:00:00Z',
            'updated_on': '2026-12-15T06:00:00Z',
            'custom_fields': [],
            'attachments': [],
          },
          {
            'id': 17856,
            'project': {'id': 2, 'name': 'CTCI'},
            'tracker': {'id': 1, 'name': 'Punch after FWD'},
            'status': {'id': 1, 'name': 'New'},
            'priority': {'id': 2, 'name': 'D'},
            'author': {'id': 18, 'name': 'WANG Hui'},
            'assigned_to': {'id': 18, 'name': 'WANG Hui'},
            'subject': '无计划日期问题',
            'created_on': '2026-12-01T04:00:00Z',
            'updated_on': '2026-12-16T06:00:00Z',
            'custom_fields': [],
            'attachments': [],
          },
        ];
        final returned = hasFilter ? [allIssues.first] : allIssues;
        return ResponseBody.fromString(
          jsonEncode({
            'issues': returned,
            'total_count': returned.length,
            'offset': 0,
            'limit': 25,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    final db = _InMemoryAppDatabase();
    const server = ServerConnection(
      id: 's-mytasks-dates',
      name: 'Test',
      baseUrl: 'https://example.test',
      apiKey: 'secret',
    );
    const meta = RedmineMetadata(
      user: RedmineUser(id: 18, login: 'wh', name: 'WANG Hui'),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            RedmineApiClient(server, dioOverride: dio),
          ),
        ],
        child: MaterialApp(
          home: MyTasksScreen(
            metadata: meta,
            nowProvider: () => DateTime(2026, 12, 18, 11, 0),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Every issue card displays 创建, 计划 (date-only or '-' when missing), and 更新 together
    expect(
      find.text('创建: ${formatLocalDateTimeOrDate('2026-12-13T04:00:00Z')}'),
      findsOneWidget,
    );
    expect(find.text('计划: 2026-12-27'), findsOneWidget);
    expect(
      find.text('更新: ${formatLocalDateTimeOrDate('2026-12-15T06:00:00Z')}'),
      findsOneWidget,
    );
    expect(
      find.text('创建: ${formatLocalDateTimeOrDate('2026-12-01T04:00:00Z')}'),
      findsOneWidget,
    );
    expect(find.text('计划: -'), findsOneWidget);
    expect(
      find.text('更新: ${formatLocalDateTimeOrDate('2026-12-16T06:00:00Z')}'),
      findsOneWidget,
    );
    expect(find.text('被指派的问题 · 打开（共 2 条）'), findsOneWidget);

    expect(find.text('时间筛选: 更新日期'), findsOneWidget);

    // Tap 近7天 preset -> filters BOTH summary table & list by updated_on=><2026-12-12|2026-12-18
    recordedSummaryQueries.clear();
    recordedIssueQueries.clear();
    await tester.tap(find.byKey(const ValueKey('my_tasks_date_preset_7d')));
    await tester.pumpAndSettle();

    expect(
      recordedSummaryQueries.last['updated_on'],
      '><2026-12-12|2026-12-18',
    );
    expect(
      recordedIssueQueries.last['updated_on'],
      '><2026-12-12|2026-12-18',
    );
    expect(find.text('2026-12-12 ~ 2026-12-18'), findsOneWidget);
    expect(find.text('被指派的问题 · 打开（共 1 条）'), findsOneWidget);
    expect(find.text('测试一下'), findsOneWidget);
    expect(find.text('无计划日期问题'), findsNothing);

    // Switch date filter field to 计划日期 -> re-queries with due_date
    recordedSummaryQueries.clear();
    recordedIssueQueries.clear();
    await tester.tap(find.byKey(const ValueKey('my_tasks_date_field_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('计划日期').last);
    await tester.pumpAndSettle();

    expect(
      recordedSummaryQueries.last['due_date'],
      '><2026-12-12|2026-12-18',
    );
    expect(
      recordedIssueQueries.last['due_date'],
      '><2026-12-12|2026-12-18',
    );

    // Tap 本月 -> due_date=><2026-12-01|2026-12-31
    await tester.tap(find.byKey(const ValueKey('my_tasks_date_preset_month')));
    await tester.pumpAndSettle();
    expect(
      recordedIssueQueries.last['due_date'],
      '><2026-12-01|2026-12-31',
    );
    expect(find.text('2026-12-01 ~ 2026-12-31'), findsOneWidget);

    // Tap clear button -> removes date range params
    await tester.tap(find.byKey(const ValueKey('my_tasks_date_clear_btn')));
    await tester.pumpAndSettle();
    expect(recordedIssueQueries.last.containsKey('due_date'), isFalse);
    expect(recordedIssueQueries.last.containsKey('created_on'), isFalse);
    expect(find.text('被指派的问题 · 打开（共 2 条）'), findsOneWidget);
  });

  testWidgets(
      'IssueDetailScreen hides edit/delete/close when web permissions are read-only and supports edit & delete when authorized at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final db = _InMemoryAppDatabase();
    const server = ServerConnection(
      id: 's-perm',
      name: 'Test',
      baseUrl: 'https://example.test',
      apiKey: 'secret',
    );
    const nonAdminMeta = RedmineMetadata(
      user: RedmineUser(id: 18, login: 'bob', name: 'Bob', admin: false),
      projects: [
        RedmineProject(
          id: 2,
          identifier: 'hse',
          name: 'HSE Finding',
          trackers: [RedmineIdName(id: 1, name: 'Finding')],
        ),
      ],
      trackers: [RedmineTracker(id: 1, name: 'Finding')],
      statuses: [
        RedmineStatus(id: 1, name: 'New'),
        RedmineStatus(id: 7, name: 'Completed'),
      ],
      priorities: [RedminePriority(id: 2, name: 'D', isDefault: true)],
      customFields: [
        RedmineCustomFieldDef(
          id: 6,
          name: 'Unit',
          fieldFormat: 'list',
          isRequired: true,
          possibleValues: [
            RedmineCustomFieldPossibleValue(value: 'U100', label: 'U100'),
            RedmineCustomFieldPossibleValue(value: 'U200', label: 'U200'),
          ],
        ),
      ],
    );
    const issue = RedmineIssue(
      id: 42,
      project: RedmineIdName(id: 2, name: 'HSE Finding'),
      tracker: RedmineIdName(id: 1, name: 'Finding'),
      status: RedmineStatus(id: 1, name: 'New'),
      priority: RedmineIdName(id: 2, name: 'D'),
      author: RedmineIdName(id: 9, name: 'Alice'),
      subject: '压缩机平台护栏松动',
      description: '二层东侧护栏螺栓缺失',
      customFields: [
        RedmineIssueCustomFieldValue(id: 6, name: 'Unit', value: 'U100'),
      ],
    );

    Map<String, dynamic> issueDetailPayload(String subject, int statusId, String statusName) => {
          'issue': {
            'id': 42,
            'project': {'id': 2, 'name': 'HSE Finding'},
            'tracker': {'id': 1, 'name': 'Finding'},
            'status': {'id': statusId, 'name': statusName},
            'priority': {'id': 2, 'name': 'D'},
            'author': {'id': 9, 'name': 'Alice'},
            'subject': subject,
            'description': '二层东侧护栏螺栓缺失',
            'custom_fields': [
              {'id': 6, 'name': 'Unit', 'value': 'U100'},
            ],
            'attachments': [],
            'journals': [],
          },
        };

    // --- Part A: Read-only web HTML hides Edit, Delete, and 拍照闭环 ---
    final roDio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    roDio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path == '/issues/42.json') {
        return ResponseBody.fromString(
          jsonEncode(issueDetailPayload('压缩机平台护栏松动', 1, 'New')),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues/42') {
        return ResponseBody.fromString(
          '<div class="issue issue-42"><h2>压缩机平台护栏松动</h2></div>',
          200,
        );
      }
      if (opts.path.contains('/memberships.json')) {
        return ResponseBody.fromString(
          jsonEncode({'memberships': [], 'total_count': 0}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            RedmineApiClient(server, dioOverride: roDio),
          ),
        ],
        child: const MaterialApp(
          home: IssueDetailScreen(initialIssue: issue, metadata: nonAdminMeta),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('issue_detail_edit_btn')), findsNothing);
    expect(find.byKey(const ValueKey('issue_detail_more_btn')), findsNothing);
    expect(find.text('拍照闭环（上传 Closed picture）'), findsNothing);

    // --- Part B: Authorized Edit + Delete HTML allows full edit & confirmed delete ---
    Map<String, dynamic>? sentPutBody;
    var deleteCalled = false;
    var currentSubject = '压缩机平台护栏松动';

    final rwDio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    rwDio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path == '/issues/42.json' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode(issueDetailPayload(currentSubject, 1, 'New')),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues/42.json' && opts.method == 'PUT') {
        sentPutBody = Map<String, dynamic>.from(opts.data as Map);
        currentSubject =
            ((sentPutBody!['issue'] as Map)['subject'] as String?) ??
                currentSubject;
        return ResponseBody.fromString('', 204);
      }
      if (opts.path == '/issues/42.json' && opts.method == 'DELETE') {
        deleteCalled = true;
        return ResponseBody.fromString('', 204);
      }
      if (opts.path == '/issues/42' && opts.method == 'GET') {
        return ResponseBody.fromString(
          '''
          <div class="contextual">
            <a class="icon icon-edit" href="/issues/42/edit">编辑</a>
            <a class="icon icon-del" data-method="delete" href="/issues/42">删除</a>
          </div>
          <div class="issue issue-42"></div>
          <form id="issue-form" action="/issues/42" method="post">
            <div id="all_attributes">
              <input id="issue_subject" name="issue[subject]" value="$currentSubject" />
              <select id="issue_status_id" name="issue[status_id]">
                <option value="1">New</option>
                <option value="7">Completed</option>
              </select>
              <label for="issue_custom_field_values_6">Unit <span class="required">*</span></label>
              <select id="issue_custom_field_values_6" name="issue[custom_field_values][6]" class="list_cf">
                <option value=""></option>
                <option value="U100">U100</option>
                <option value="U200">U200</option>
              </select>
            </div>
            <textarea id="issue_notes" name="issue[notes]"></textarea>
          </form>
          ''',
          200,
        );
      }
      if (opts.path.contains('/memberships.json')) {
        return ResponseBody.fromString(
          jsonEncode({'memberships': [], 'total_count': 0}),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    bool? poppedResult;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(
            RedmineApiClient(server, dioOverride: rwDio),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    poppedResult = await Navigator.of(ctx).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => const IssueDetailScreen(
                          initialIssue: issue,
                          metadata: nonAdminMeta,
                        ),
                      ),
                    );
                  },
                  child: const Text('OPEN_DETAIL'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('OPEN_DETAIL'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('issue_detail_edit_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('issue_detail_more_btn')), findsOneWidget);
    expect(find.text('拍照闭环（上传 Closed picture）'), findsOneWidget);

    // Open EditIssueScreen, modify subject, and save
    await tester.tap(find.byKey(const ValueKey('issue_detail_edit_btn')));
    await tester.pumpAndSettle();
    expect(find.text('编辑问题 #42'), findsOneWidget);

    final subjectField = find.widgetWithText(TextFormField, '压缩机平台护栏松动');
    expect(subjectField, findsOneWidget);
    await tester.enterText(subjectField, '压缩机平台护栏已加固待复检');
    await tester.tap(find.text('保存修改到 Redmine'));
    await tester.pumpAndSettle();

    expect(sentPutBody, isNotNull);
    expect((sentPutBody!['issue'] as Map)['subject'], '压缩机平台护栏已加固待复检');
    expect(find.text('压缩机平台护栏已加固待复检'), findsOneWidget);

    // Trigger Delete from More menu and confirm
    await tester.tap(find.byKey(const ValueKey('issue_detail_more_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除问题'));
    await tester.pumpAndSettle();
    expect(find.text('确认删除问题'), findsOneWidget);

    await tester.tap(find.text('永久删除'));
    await tester.pumpAndSettle();

    expect(deleteCalled, isTrue);
    expect(poppedResult, isTrue);
    expect(find.text('OPEN_DETAIL'), findsOneWidget);
  });

  testWidgets(
      'IssueListScreen supports asc/desc sorting before & after keyword search without duplicating #973 at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final db = _InMemoryAppDatabase();
    const server = ServerConnection(
      id: 's-sort',
      name: 'Test Server',
      baseUrl: 'https://example.test',
      apiKey: 'secret',
      isDefault: true,
      lastProjectId: 2,
    );
    await db.upsertServer(server);

    const meta = RedmineMetadata(
      user: RedmineUser(id: 18, login: 'bob', name: 'Bob'),
      projects: [
        RedmineProject(id: 2, identifier: 'hse', name: 'HSE Finding'),
      ],
      trackers: [RedmineTracker(id: 1, name: 'Finding')],
      statuses: [RedmineStatus(id: 1, name: 'New')],
      priorities: [RedminePriority(id: 2, name: 'D', isDefault: true)],
      customFields: [
        RedmineCustomFieldDef(
          id: 6,
          name: 'Unit',
          fieldFormat: 'list',
          possibleValues: [
            RedmineCustomFieldPossibleValue(
              value: '5402成品仓库',
              label: '5402成品仓库',
            ),
          ],
        ),
      ],
    );

    final allIssues = [
      {
        'id': 1009,
        'project': {'id': 2, 'name': 'HSE Finding'},
        'tracker': {'id': 1, 'name': 'Finding'},
        'status': {'id': 1, 'name': 'New'},
        'priority': {'id': 2, 'name': 'D'},
        'author': {'id': 1, 'name': 'Alice'},
        'subject': '桌面卫生整理',
        'description': '',
        'custom_fields': [
          {'id': 6, 'name': 'Unit', 'value': '5402成品仓库'},
        ],
        'attachments': [],
      },
      for (var i = 1008; i > 973; i--)
        {
          'id': i,
          'project': {'id': 2, 'name': 'HSE Finding'},
          'tracker': {'id': 1, 'name': 'Finding'},
          'status': {'id': 1, 'name': 'New'},
          'priority': {'id': 2, 'name': 'D'},
          'author': {'id': 1, 'name': 'Alice'},
          'subject': '其他区域巡检项 #$i',
          'description': '',
          'custom_fields': [
            {'id': 6, 'name': 'Unit', 'value': 'U100'},
          ],
          'attachments': [],
        },
      {
        'id': 973,
        'project': {'id': 2, 'name': 'HSE Finding'},
        'tracker': {'id': 1, 'name': 'Finding'},
        'status': {'id': 1, 'name': 'New'},
        'priority': {'id': 2, 'name': 'D'},
        'author': {'id': 1, 'name': 'Alice'},
        'subject': '成品仓库 电焊机接头绝缘套筒缺失',
        'description': '',
        'custom_fields': [
          {'id': 6, 'name': 'Unit', 'value': '5402成品仓库'},
        ],
        'attachments': [],
      },
    ];

    final requestedSorts = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path == '/projects/2/issues.json') {
        final sort = opts.queryParameters['sort']?.toString() ?? 'id:desc';
        final offset = (opts.queryParameters['offset'] as num?)?.toInt() ?? 0;
        final limit = (opts.queryParameters['limit'] as num?)?.toInt() ?? 25;
        requestedSorts.add(sort);

        final ordered = !sort.endsWith(':desc')
            ? allIssues.reversed.toList()
            : List<Map<String, dynamic>>.from(allIssues);
        final slice = offset >= ordered.length
            ? const <Map<String, dynamic>>[]
            : ordered.sublist(
                offset,
                (offset + limit) > ordered.length
                    ? ordered.length
                    : (offset + limit),
              );
        return ResponseBody.fromString(
          jsonEncode({
            'issues': slice,
            'total_count': ordered.length,
            'offset': offset,
            'limit': limit,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeServerProvider.overrideWithValue(server),
          apiClientProvider.overrideWithValue(
            RedmineApiClient(server, dioOverride: dio),
          ),
          metadataProvider.overrideWith((_) async => meta),
        ],
        child: const MaterialApp(home: IssueListScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(requestedSorts.last, 'id:desc');
    expect(find.text('排序: 编号 #ID'), findsOneWidget);
    expect(find.text('降序'), findsOneWidget);

    // Expand filter drawer and search "成品仓库"
    await tester.tap(find.byIcon(Icons.filter_alt));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '成品仓库');
    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle();

    // Matches both #1009 and #973 once each, zero duplicates, accurate count
    expect(find.text('#1009'), findsOneWidget);
    expect(find.text('#973'), findsOneWidget);
    expect(find.text('共匹配 2 条'), findsOneWidget);
    expect(find.textContaining('加载更多'), findsNothing);

    // Toggle sort direction to Ascending WHILE filtered -> #973 comes before #1009
    await tester.tap(find.byKey(const ValueKey('issue_list_sort_dir_btn')));
    await tester.pumpAndSettle();
    expect(requestedSorts.last, 'id');
    expect(find.text('升序'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('#973')).dy,
      lessThan(tester.getTopLeft(find.text('#1009')).dy),
    );

    // Collapse filter drawer -> active filter summary bar is visible -> tap clear
    await tester.tap(find.byIcon(Icons.filter_alt_off));
    await tester.pumpAndSettle();
    expect(find.textContaining('已筛选: "成品仓库"'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('issue_list_clear_filters_btn')));
    await tester.pumpAndSettle();
    expect(find.textContaining('已筛选:'), findsNothing);
    expect(find.text('共 37 条'), findsOneWidget);
  });

  testWidgets(
      'Switching servers waits for new metadata and never hits 404 on old projectId at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    const serverA = ServerConnection(
      id: 'srv-a',
      name: 'OldSrv',
      baseUrl: 'https://old.example.test',
      apiKey: 'key-a',
      isDefault: true,
    );
    const serverB = ServerConnection(
      id: 'srv-b',
      name: 'PMMA',
      baseUrl: 'https://pmma.example.test',
      apiKey: 'key-b',
      isDefault: true,
    );

    const metaA = RedmineMetadata(
      serverId: 'srv-a',
      projects: [
        RedmineProject(id: 10, identifier: 'old-proj', name: 'Old Project'),
      ],
      trackers: [RedmineTracker(id: 1, name: 'Punch')],
      statuses: [RedmineStatus(id: 1, name: 'New', isClosed: false)],
      priorities: [RedminePriority(id: 3, name: 'C', isDefault: true)],
    );
    const metaB = RedmineMetadata(
      serverId: 'srv-b',
      projects: [
        RedmineProject(id: 2, identifier: 'internal-test', name: 'Internal Test'),
      ],
      trackers: [RedmineTracker(id: 1, name: 'Finding')],
      statuses: [RedmineStatus(id: 1, name: 'New', isClosed: false)],
      priorities: [RedminePriority(id: 3, name: 'C', isDefault: true)],
    );

    final requestsByHost = <String>[];
    final dioA = Dio(BaseOptions(baseUrl: 'https://old.example.test'));
    dioA.httpClientAdapter = _WidgetStubAdapter((opts) async {
      requestsByHost.add('A:${opts.path}');
      if (opts.path == '/projects/10/issues.json') {
        return ResponseBody.fromString(
          jsonEncode({
            'issues': [
              {
                'id': 101,
                'project': {'id': 10, 'name': 'Old Project'},
                'tracker': {'id': 1, 'name': 'Punch'},
                'status': {'id': 1, 'name': 'New'},
                'priority': {'id': 3, 'name': 'C'},
                'author': {'id': 1, 'name': 'Alice'},
                'subject': 'Old server issue',
                'description': '',
                'custom_fields': [],
                'attachments': [],
              },
            ],
            'total_count': 1,
            'offset': 0,
            'limit': 25,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    final dioB = Dio(BaseOptions(baseUrl: 'https://pmma.example.test'));
    dioB.httpClientAdapter = _WidgetStubAdapter((opts) async {
      requestsByHost.add('B:${opts.path}');
      if (opts.path == '/projects/2/issues.json') {
        return ResponseBody.fromString(
          jsonEncode({
            'issues': [
              {
                'id': 201,
                'project': {'id': 2, 'name': 'Internal Test'},
                'tracker': {'id': 1, 'name': 'Finding'},
                'status': {'id': 1, 'name': 'New'},
                'priority': {'id': 3, 'name': 'C'},
                'author': {'id': 2, 'name': 'Bob'},
                'subject': 'PMMA Internal Test issue',
                'description': '',
                'custom_fields': [],
                'attachments': [],
              },
            ],
            'total_count': 1,
            'offset': 0,
            'limit': 25,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      // Old project ID /projects/10/issues.json would 404 on PMMA!
      return ResponseBody.fromString('{}', 404);
    });

    final currentSrvProvider = StateProvider<ServerConnection>((_) => serverA);
    final serverBMetaCompleter = Completer<RedmineMetadata>();

    late WidgetRef capturedRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeServerProvider.overrideWith((ref) => ref.watch(currentSrvProvider)),
          apiClientProvider.overrideWith((ref) {
            final s = ref.watch(activeServerProvider)!;
            return RedmineApiClient(
              s,
              dioOverride: s.id == 'srv-a' ? dioA : dioB,
            );
          }),
          metadataProvider.overrideWith((ref) async {
            final s = ref.watch(activeServerProvider);
            if (s?.id == 'srv-a') return metaA;
            return serverBMetaCompleter.future;
          }),
        ],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const IssueListScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('#101'), findsOneWidget);
    expect(find.text('OldSrv'), findsOneWidget);

    // Switch to new server PMMA while its metadata is still loading
    capturedRef.read(currentSrvProvider.notifier).state = serverB;
    await tester.pump();
    await tester.pump();

    // PMMA must NEVER receive /projects/10/issues.json from the old server!
    expect(requestsByHost.contains('B:/projects/10/issues.json'), isFalse);
    expect(find.text('PMMA'), findsOneWidget);

    // Now PMMA's metadata resolves with Internal Test (id: 2)
    serverBMetaCompleter.complete(metaB);
    await tester.pumpAndSettle();

    expect(requestsByHost.contains('B:/projects/10/issues.json'), isFalse);
    expect(requestsByHost.contains('B:/projects/2/issues.json'), isTrue);
    expect(find.text('#201'), findsOneWidget);
    expect(find.text('PMMA Internal Test issue'), findsOneWidget);
    expect(find.text('Internal Test'), findsOneWidget);
  });

  testWidgets(
      'IssueListScreen falls back to All Projects on project 404 and formats 404 errors at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    const server = ServerConnection(
      id: 'srv-404',
      name: 'PMMA',
      baseUrl: 'https://pmma.example.test',
      apiKey: 'key-404',
      isDefault: true,
    );
    await db.upsertServer(server);

    const meta = RedmineMetadata(
      serverId: 'srv-404',
      projects: [
        RedmineProject(id: 99, identifier: 'no-issues', name: 'No Issues'),
      ],
      trackers: [RedmineTracker(id: 1, name: 'Finding')],
      statuses: [RedmineStatus(id: 1, name: 'New', isClosed: false)],
      priorities: [RedminePriority(id: 3, name: 'C', isDefault: true)],
    );

    var failAllIssuesToo = false;
    final dio = Dio(BaseOptions(baseUrl: 'https://pmma.example.test'));
    dio.httpClientAdapter = _WidgetStubAdapter((opts) async {
      if (opts.path == '/projects/99/issues.json') {
        return ResponseBody.fromString('{"status": 404}', 404);
      }
      if (opts.path == '/issues.json' && !failAllIssuesToo) {
        return ResponseBody.fromString(
          jsonEncode({
            'issues': [
              {
                'id': 501,
                'project': {'id': 2, 'name': 'Other Project'},
                'tracker': {'id': 1, 'name': 'Finding'},
                'status': {'id': 1, 'name': 'New'},
                'priority': {'id': 3, 'name': 'C'},
                'author': {'id': 1, 'name': 'Alice'},
                'subject': 'Fallback All-Projects Issue',
                'description': '',
                'custom_fields': [],
                'attachments': [],
              },
            ],
            'total_count': 1,
            'offset': 0,
            'limit': 25,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      return ResponseBody.fromString('{"status": 404}', 404);
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeServerProvider.overrideWithValue(server),
          apiClientProvider.overrideWithValue(
            RedmineApiClient(server, dioOverride: dio),
          ),
          metadataProvider.overrideWith((_) async => meta),
        ],
        child: const MaterialApp(home: IssueListScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Auto-fell back to /issues.json and showed #501 + localized fallback SnackBar
    expect(find.text('#501'), findsOneWidget);
    expect(find.text('Fallback All-Projects Issue'), findsOneWidget);
    expect(find.text('全部项目'), findsOneWidget);
    expect(find.textContaining('全部项目'), findsWidgets);

    // Pump with a fresh cache & failing /issues.json to verify localized 404 UI
    failAllIssuesToo = true;
    final db2 = _InMemoryAppDatabase();
    await db2.upsertServer(server);
    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('part_b'),
        overrides: [
          appDatabaseProvider.overrideWithValue(db2),
          activeServerProvider.overrideWithValue(server),
          apiClientProvider.overrideWithValue(
            RedmineApiClient(server, dioOverride: dio),
          ),
          metadataProvider.overrideWith((_) async => meta),
        ],
        child: const MaterialApp(home: IssueListScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('目标不存在或 URL 有误（HTTP 404）'), findsOneWidget);
    expect(find.textContaining('DioException'), findsNothing);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('ServersScreen pops back to parent after saving a new default server',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    await db.upsertServer(
      const ServerConnection(
        id: 'srv-old',
        name: 'Existing',
        baseUrl: 'https://old.example.test',
        apiKey: 'k1',
        isDefault: true,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ServersScreen()),
                  ),
                  child: const Text('打开服务器管理'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开服务器管理'));
    await tester.pumpAndSettle();
    expect(find.text('Redmine 服务器管理'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add).first);
    await tester.pumpAndSettle();
    expect(find.text('新增 Redmine 服务器'), findsOneWidget);

    final fields = find.byType(TextFormField);
    // Default auth type is 账号密码:
    // Field 0: name (leave empty to derive), Field 1: URL, Field 2: username, Field 3: password
    await tester.enterText(fields.at(1), 'https://pmma.example.test/pmma');
    await tester.enterText(fields.at(2), 'pmma-user');
    await tester.enterText(fields.at(3), 'pmma-pass');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    // Both dialog and ServersScreen popped automatically back to parent screen
    expect(find.text('打开服务器管理'), findsOneWidget);
    expect(find.text('Redmine 服务器管理'), findsNothing);
    final saved = await db.listServers();
    expect(saved.length, 2);
    expect(
      saved.firstWhere((s) => s.baseUrl.contains('pmma')).isDefault,
      isTrue,
    );
  });

  testWidgets(
      'CreateIssueScreen executes cached site scripts for priority filter, default, indicator, and submit block at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    const pigocServer = ServerConnection(
      id: 'srv-pigoc',
      name: 'Pigoc',
      baseUrl: 'https://redmine.pigoc.uk',
      apiKey: 'k1',
      isDefault: true,
    );
    await db.upsertServer(pigocServer);

    final script1 = File('test/fixtures/site_scripts/priority_by_tracker.js')
        .readAsStringSync();
    final script2 =
        File('test/fixtures/site_scripts/default_priority_new_issue.js')
            .readAsStringSync();
    final script3 =
        File('test/fixtures/site_scripts/general_topic_validation.js')
            .readAsStringSync();
    final analyzed = SiteScriptEngine.analyzeScripts(
      serverId: 'srv-pigoc',
      projectId: 1,
      rawSources: [script1, script2, script3],
    );
    await db.replaceSiteScripts('srv-pigoc', 1, analyzed);

    await db.saveFieldDefaults('srv-pigoc', 1, {
      'tracker_id': 10,
      'priority_id': 3,
      'custom_fields': <String, String>{},
    });

    const meta = RedmineMetadata(
      projects: [
        RedmineProject(
          id: 1,
          name: 'Demo Project',
          identifier: 'demo',
          trackers: [
            RedmineIdName(id: 4, name: 'MC'),
            RedmineIdName(id: 10, name: 'Punch after FWD'),
          ],
        ),
      ],
      trackers: [
        RedmineTracker(id: 4, name: 'MC'),
        RedmineTracker(id: 10, name: 'Punch after FWD'),
      ],
      statuses: [RedmineStatus(id: 1, name: 'New')],
      priorities: [
        RedminePriority(id: 1, name: 'Low'),
        RedminePriority(id: 3, name: 'High'),
        RedminePriority(id: 4, name: 'Urgent'),
        RedminePriority(id: 10, name: 'Punch A'),
        RedminePriority(id: 11, name: 'Punch B'),
        RedminePriority(id: 12, name: 'Punch C'),
        RedminePriority(id: 16, name: 'Critical'),
      ],
      hasAuthoritativeCustomFields: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeServerProvider.overrideWithValue(pigocServer),
          apiClientProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: kSupportedAppLocales,
          home: CreateIssueScreen(metadata: meta, initialProjectId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Scrollable), findsWidgets);

    // Debug button should appear in AppBar in test/debug mode and inspect scripts
    final debugBtn = find.byIcon(Icons.bug_report_outlined);
    expect(debugBtn, findsOneWidget);
    await tester.tap(debugBtn);
    await tester.pumpAndSettle();
    expect(find.text('站点脚本调试 (Debug)'), findsOneWidget);
    expect(find.text('已启用 3'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // Enter subject containing "通项" while Step 2 is visible at the top
    await tester.enterText(find.byType(TextFormField).first, '通项整改');
    await tester.pumpAndSettle();

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Punch after FWD'),
      200,
      scrollable: mainScrollable,
    );

    // Tracker 10 default priority should be overridden to 12 (Punch C)
    expect(find.text('Punch C'), findsOneWidget);
    // Rule indicator uses lowercase 'i' icon (never magic wand) and opens lightweight tooltip
    expect(find.byIcon(Icons.auto_fix_high_outlined), findsNothing);
    final indicatorFinder = find.byIcon(Icons.info_outline);
    expect(indicatorFinder, findsOneWidget);

    await tester.tap(indicatorFinder);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('规则限制'), findsOneWidget);
    expect(find.textContaining('站点规则说明'), findsNothing);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Verify hidden priorities (10, 11, 16) are filtered out under Tracker 10
    await tester.tap(find.text('Punch C'));
    await tester.pumpAndSettle();
    expect(find.text('Punch A'), findsNothing);
    expect(find.text('Critical'), findsNothing);
    await tester.tap(find.text('Punch C').last);
    await tester.pumpAndSettle();

    // Switch Tracker to 4 (MC), where Punch A (10) is NOT hidden
    await tester.tap(find.text('Punch after FWD'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('MC').last);
    await tester.pumpAndSettle();

    // Pick Punch A (10)
    await tester.tap(find.text('Punch C'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Punch A').last);
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('提交到 Redmine'),
      200,
      scrollable: mainScrollable,
    );
    await tester.tap(find.text('提交到 Redmine'));
    await tester.pumpAndSettle();

    // Blocked by Image 3/4 script with exact alert text
    expect(find.text('站点规则校验未通过'), findsOneWidget);
    expect(find.text('General Topic please choice Punch C'), findsOneWidget);
  });

  testWidgets(
      'CreateIssueScreen PMMA readonly field shows lock and i icon without redundant helperText',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    const pmmaServer = ServerConnection(
      id: 'srv-pmma',
      name: 'PMMA',
      baseUrl: 'https://redmine.ctci.com/pmma',
      apiKey: 'k1',
      isDefault: true,
    );
    await db.upsertServer(pmmaServer);

    final pmmaSrc =
        File('test/fixtures/site_scripts/pmma_unit_subsystem.js').readAsStringSync();
    await db.replaceSiteScripts(
      'srv-pmma',
      1,
      SiteScriptEngine.analyzeScripts(
        serverId: 'srv-pmma',
        projectId: 1,
        rawSources: [pmmaSrc],
      ),
    );

    const meta = RedmineMetadata(
      projects: [
        RedmineProject(
          id: 1,
          name: 'Internal Test',
          identifier: 'internal-test',
          issueCustomFieldIds: [8, 9, 11],
        ),
      ],
      trackers: [RedmineTracker(id: 1, name: 'Finding')],
      statuses: [RedmineStatus(id: 1, name: 'New')],
      priorities: [RedminePriority(id: 3, name: 'C', isDefault: true)],
      customFields: [
        RedmineCustomFieldDef(
          id: 8,
          name: 'Unit',
          fieldFormat: 'list',
          possibleValues: [
            RedmineCustomFieldPossibleValue(value: '500', label: '500'),
          ],
        ),
        RedmineCustomFieldDef(
          id: 9,
          name: 'Sub Sys No.',
          fieldFormat: 'list',
          possibleValues: [
            RedmineCustomFieldPossibleValue(
              value: '500-U-01-01',
              label: '500-U-01-01',
            ),
            RedmineCustomFieldPossibleValue(
              value: '1200-U-01-01',
              label: '1200-U-01-01',
            ),
          ],
        ),
        RedmineCustomFieldDef(
          id: 11,
          name: 'Sub System Description',
          fieldFormat: 'string',
        ),
      ],
      hasAuthoritativeCustomFields: true,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeServerProvider.overrideWithValue(pmmaServer),
          apiClientProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppStrings.localizationsDelegates,
          supportedLocales: kSupportedAppLocales,
          home: CreateIssueScreen(metadata: meta, initialProjectId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Sub System Description'),
      200,
      scrollable: mainScrollable,
    );

    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsNWidgets(2));
    expect(find.text('由站点脚本自动填充（只读）'), findsNothing);
  });

  testWidgets(
      'HelpAboutScreen opens GitHub URL, copies URL, checks latest version, and triggers Android download/install',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    String? clipboardText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>?;
          clipboardText = args?['text']?.toString();
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null),
    );

    final launcher = _FakePlatformLauncher(
      isAndroid: true,
      canInstall: true,
    );
    var returnNewVersion = false;
    final service = _FakeAppUpdateService(
      checkHandler: () async {
        if (!returnNewVersion) {
          return const UpdateCheckResult(
            currentVersion: kAppVersion,
            latest: AppReleaseInfo(
              tagName: 'v$kAppVersion',
              version: kAppVersion,
              title: 'v$kAppVersion',
              notes: '',
              htmlUrl: kGithubReleasesPageUrl,
              assets: [],
            ),
            hasUpdate: false,
            isDebugChannel: false,
            missingFlavorAsset: false,
          );
        }
        return const UpdateCheckResult(
          currentVersion: kAppVersion,
          latest: AppReleaseInfo(
            tagName: 'v1.0.10',
            version: '1.0.10',
            title: 'Redmine Field v1.0.10',
            notes: '- 新增自动检查更新与 APK 安装',
            htmlUrl: '$kGithubRepoUrl/releases/tag/v1.0.10',
            assets: [
              ReleaseAsset(
                name: 'redmine-field-v1.0.10-android.apk',
                downloadUrl:
                    '$kGithubRepoUrl/releases/download/v1.0.10/redmine-field-v1.0.10-android.apk',
                size: 1024 * 1024,
              ),
            ],
          ),
          hasUpdate: true,
          isDebugChannel: false,
          matchedAndroidAsset: ReleaseAsset(
            name: 'redmine-field-v1.0.10-android.apk',
            downloadUrl:
                '$kGithubRepoUrl/releases/download/v1.0.10/redmine-field-v1.0.10-android.apk',
            size: 1024 * 1024,
          ),
          missingFlavorAsset: false,
        );
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppStrings.localizationsDelegates,
        supportedLocales: kSupportedAppLocales,
        home: HelpAboutScreen(
          updateService: service,
          platformLauncher: launcher,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final mainScrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('检查更新'),
      200,
      scrollable: mainScrollable,
    );
    await tester.pumpAndSettle();

    // 1. Tap GitHub URL -> openUrl called
    await tester.tap(find.text(kGithubRepoUrl));
    await tester.pumpAndSettle();
    expect(launcher.openedUrls, [kGithubRepoUrl]);

    // 2. Tap copy button -> Clipboard updated & SnackBar shown
    await tester.tap(find.byTooltip('复制 GitHub 地址'));
    await tester.pumpAndSettle();
    expect(clipboardText, kGithubRepoUrl);
    expect(find.text('已复制 GitHub 仓库地址'), findsOneWidget);

    // 3. Check for updates -> already latest
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(find.text('当前已是最新版本 (v$kAppVersion)'), findsOneWidget);

    // 4. Check for updates -> new version dialog -> Download & Install
    returnNewVersion = true;
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('v$kAppVersion → v1.0.10'), findsOneWidget);
    expect(find.text('- 新增自动检查更新与 APK 安装'), findsOneWidget);

    await tester.tap(find.text('立即下载并安装'));
    await tester.pumpAndSettle();
    expect(launcher.installedApkPaths, ['/tmp/updates/redmine-field-v1.0.10-android.apk']);
  });

  testWidgets(
      'Update dialog auto-refreshes metadata on download failure and prevents error banner overlap at 360x780',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final launcher = _FakePlatformLauncher(
      isAndroid: true,
      canInstall: true,
    );
    var checkCount = 0;
    var downloadCount = 0;
    var alwaysFail = true;

    final service = _FakeAppUpdateService(
      checkHandler: () async {
        checkCount++;
        return UpdateCheckResult(
          currentVersion: kAppVersion,
          latest: AppReleaseInfo(
            tagName: 'v1.0.10',
            version: '1.0.10',
            title: 'Redmine Field v1.0.10',
            notes: List.filled(6, '更新说明详情：修复问题并优化稳定性。').join('\n'),
            htmlUrl: '$kGithubRepoUrl/releases/tag/v1.0.10',
            assets: [
              ReleaseAsset(
                name: 'redmine-field-v1.0.10-android.apk',
                downloadUrl:
                    '$kGithubRepoUrl/releases/download/v1.0.10/redmine-field-v1.0.10-android.apk',
                size: checkCount == 1 ? 70375209 : 70374103,
              ),
            ],
          ),
          hasUpdate: true,
          isDebugChannel: false,
          matchedAndroidAsset: ReleaseAsset(
            name: 'redmine-field-v1.0.10-android.apk',
            downloadUrl:
                '$kGithubRepoUrl/releases/download/v1.0.10/redmine-field-v1.0.10-android.apk',
            size: checkCount == 1 ? 70375209 : 70374103,
          ),
          missingFlavorAsset: false,
        );
      },
      downloadHandler: (asset) async {
        downloadCount++;
        if (alwaysFail) {
          throw const AppUpdateException(
            'Size mismatch: expected 70375209, got 70374103',
          );
        }
        return ApkDownloadResult(
          filePath: '/tmp/updates/${asset.name}',
          sha256Verified: true,
        );
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppStrings.localizationsDelegates,
        supportedLocales: kSupportedAppLocales,
        home: HelpAboutScreen(
          updateService: service,
          platformLauncher: launcher,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('检查更新'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('检查更新'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();

    // 1. Both initial and auto-refreshed attempt fail -> shows error banner WITHOUT overlapping buttons
    await tester.tap(find.text('立即下载并安装'));
    await tester.pumpAndSettle();
    expect(checkCount, 2);
    expect(downloadCount, 2);
    final errFinder = find.textContaining('下载或校验失败');
    expect(errFinder, findsOneWidget);

    final errRect = tester.getRect(errFinder);
    for (final label in ['立即下载并安装', '稍后再说', '复制链接', '浏览器打开']) {
      final btnRect = tester.getRect(find.text(label));
      expect(
        errRect.bottom,
        lessThanOrEqualTo(btnRect.top + 1),
        reason: 'Error banner must sit above $label button without overlapping',
      );
    }

    // 2. Now make subsequent refreshed download succeed -> retry installs cleanly
    alwaysFail = false;
    await tester.tap(find.text('立即下载并安装'));
    await tester.pumpAndSettle();
    expect(
      launcher.installedApkPaths,
      ['/tmp/updates/redmine-field-v1.0.10-android.apk'],
    );
  });

  testWidgets('HelpAboutScreen hides Check for Updates button on Web', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppStrings.localizationsDelegates,
        supportedLocales: kSupportedAppLocales,
        home: HelpAboutScreen(
          platformLauncher: _FakePlatformLauncher(isWeb: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('查看开源软件许可'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('查看开源软件许可'), findsOneWidget);
    expect(find.text('检查更新'), findsNothing);
  });

  testWidgets(
      'ServersScreen connection test fails with REST API guidance when server falls back to anonymous, while still allowing Save',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    final dio = Dio(BaseOptions(baseUrl: 'https://redmine7.example.com'))
      ..httpClientAdapter = _WidgetStubAdapter((opts) async {
        if (opts.path == '/users/current.json') {
          return ResponseBody.fromString('Forbidden', 403);
        }
        if (opts.path == '/projects.json') {
          return ResponseBody.fromString(
            jsonEncode({
              'projects': [
                {'id': 1, 'identifier': 'fwd', 'name': 'Fwd'}
              ]
            }),
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json']
            },
          );
        }
        return ResponseBody.fromString('{}', 404);
      });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: ServersScreen(
            clientFactory: (server) => RedmineApiClient(
              server,
              dioOverride: dio,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('添加 Redmine 服务器').first);
    await tester.pumpAndSettle();

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'https://redmine7.example.com');
    await tester.enterText(fields.at(2), 'admin');
    await tester.enterText(fields.at(3), 'secret');
    await tester.pump();

    await tester.tap(find.text('测试连接'));
    await tester.pumpAndSettle();

    expect(find.textContaining('连接成功'), findsNothing);
    expect(find.textContaining('启用 REST web service'), findsOneWidget);
    expect(find.textContaining('管理 → 配置 → 集成'), findsOneWidget);

    // Save remains enabled even after a failed connection test
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final saved = await db.listServers();
    expect(saved, hasLength(1));
    expect(saved.first.username, 'admin');
  });

  testWidgets(
      'OutboxScreen displays HTTP 403 permission error cleanly instead of misreporting as 422',
      (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);

    final db = _InMemoryAppDatabase();
    final now = DateTime(2026, 12, 23, 14, 24);
    await db.upsertOutboxDraft(
      OutboxDraft(
        id: 'draft-403-legacy',
        serverId: 'srv-1',
        type: OutboxDraftType.create,
        projectId: 1,
        projectName: 'Fwd',
        summary: '错了不是那个',
        payload: {'project_id': 1, 'subject': '错了不是那个'},
        status: OutboxStatus.failed,
        errorMessage:
            'DioException [bad response]: This exception was thrown because the response has a status code of 403',
        createdAt: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          apiClientProvider.overrideWithValue(null),
        ],
        child: const MaterialApp(
          home: OutboxScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('权限不足（HTTP 403）'), findsOneWidget);
    expect(find.textContaining('表单校验未通过（422）'), findsNothing);
  });
}

class _FakePlatformLauncher implements PlatformLauncher {
  @override
  final bool isAndroid;
  @override
  bool get isIOS => false;
  @override
  final bool isWeb;

  final bool canInstall;
  final List<String> openedUrls = [];
  final List<String> installedApkPaths = [];

  _FakePlatformLauncher({
    this.isAndroid = false,
    this.isWeb = false,
    this.canInstall = true,
  });

  @override
  Future<bool> openUrl(String url) async {
    openedUrls.add(url);
    return true;
  }

  @override
  Future<bool> canRequestPackageInstalls() async => canInstall;

  @override
  Future<bool> openInstallPermissionSettings() async => true;

  @override
  Future<bool> installApk(String filePath) async {
    installedApkPaths.add(filePath);
    return true;
  }
}

class _FakeAppUpdateService extends AppUpdateService {
  final Future<UpdateCheckResult> Function() checkHandler;
  final Future<ApkDownloadResult> Function(ReleaseAsset asset)? downloadHandler;

  _FakeAppUpdateService({
    required this.checkHandler,
    this.downloadHandler,
  });

  @override
  Future<UpdateCheckResult> checkForUpdate({
    required String currentVersion,
    bool? isDebugBuild,
  }) =>
      checkHandler();

  @override
  Future<ApkDownloadResult> downloadAndVerifyApk({
    required ReleaseAsset asset,
    ReleaseAsset? checksumAsset,
    void Function(int received, int total)? onProgress,
    void Function(String? mirrorName)? onSourceChanged,
    void Function()? onVerifying,
    CancelToken? cancelToken,
  }) async {
    if (downloadHandler != null) {
      return downloadHandler!(asset);
    }
    onSourceChanged?.call(null);
    onProgress?.call(asset.size, asset.size);
    onVerifying?.call();
    return ApkDownloadResult(
      filePath: '/tmp/updates/${asset.name}',
      sha256Verified: true,
    );
  }
}
