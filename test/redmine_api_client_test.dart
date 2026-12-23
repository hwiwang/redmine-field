import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:redmine_field/data/api/redmine_api_client.dart';
import 'package:redmine_field/data/models/redmine_models.dart';
import 'package:redmine_field/l10n/app_localizations.dart';
import 'package:redmine_field/utils/journal_formatter.dart';
import 'package:redmine_field/utils/redmine_form_schema_parser.dart';
import 'package:redmine_field/utils/redmine_validation_helper.dart';

class _StubAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) handler;

  _StubAdapter(this.handler);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

void main() {
  test('auto-discovers As-found / Closed attachment CFs across shssbr and pigoc', () {
    const shssbrCfs = [
      RedmineCustomFieldDef(id: 6, name: 'Unit', fieldFormat: 'list'),
      RedmineCustomFieldDef(
          id: 7, name: 'As-found picture', fieldFormat: 'attachment'),
      RedmineCustomFieldDef(
          id: 8, name: 'Closed picture', fieldFormat: 'attachment'),
    ];
    expect(findAsFoundPictureField(shssbrCfs)?.id, 7);
    expect(findClosedPictureField(shssbrCfs)?.id, 8);

    const pigocCfs = [
      RedmineCustomFieldDef(id: 7, name: 'Ref Code', fieldFormat: 'string'),
      RedmineCustomFieldDef(
          id: 9, name: 'Closed picture', fieldFormat: 'attachment'),
      RedmineCustomFieldDef(
          id: 10, name: 'As-found picture', fieldFormat: 'attachment'),
    ];
    expect(findAsFoundPictureField(pigocCfs)?.id, 10);
    expect(findClosedPictureField(pigocCfs)?.id, 9);
  });

  test('findDefaultCloseStatus prioritizes Completed before Closed', () {
    const statuses = [
      RedmineStatus(id: 1, name: 'New', isClosed: false),
      RedmineStatus(id: 2, name: 'In Progress', isClosed: false),
      RedmineStatus(id: 3, name: 'Completed', isClosed: false),
      RedmineStatus(id: 5, name: 'Closed', isClosed: true),
    ];
    expect(findDefaultCloseStatus(statuses)?.id, 3);
    expect(findDefaultCloseStatus(statuses)?.name, 'Completed');
  });

  test('buildIssueMutationBody binds first photo token to attachment CF and extra photos to uploads', () {
    final body = RedmineApiClient.buildIssueMutationBody(
      fields: {
        'project_id': 1,
        'subject': '5401MCC门禁缺失',
        'custom_fields': [
          {'id': 6, 'value': '5401区域MCC'},
        ],
      },
      uploadedPhotos: const [
        UploadedFileToken(token: '100.aaa', filename: 'p1.jpg'),
        UploadedFileToken(token: '101.bbb', filename: 'p2.jpg'),
      ],
      targetPhotoCfId: 7,
    );

    final issue = body['issue'] as Map<String, dynamic>;
    final cfs = issue['custom_fields'] as List<Map<String, dynamic>>;
    expect(cfs.length, 2);
    expect(cfs.firstWhere((c) => c['id'] == 7)['value'], {
      'token': '100.aaa',
      'filename': 'p1.jpg',
    });

    final uploads = issue['uploads'] as List<Map<String, dynamic>>;
    expect(uploads.length, 1);
    expect(uploads.first['token'], '101.bbb');
  });

  test('RedmineApiClient uploads binary and creates issue using mocked Dio', () async {
    final recordedRequests = <String>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      recordedRequests.add('${opts.method} ${opts.path}');
      if (opts.path == '/uploads.json') {
        expect(opts.headers['Content-Type'], 'application/octet-stream');
        expect(opts.queryParameters['filename'], 'defect.jpg');
        return ResponseBody.fromString(
          jsonEncode({
            'upload': {'token': '77.token'}
          }),
          201,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues.json' && opts.method == 'POST') {
        final data = opts.data as Map<String, dynamic>;
        final cfs = (data['issue'] as Map)['custom_fields'] as List;
        expect(cfs.first['value'], {
          'token': '77.token',
          'filename': 'defect.jpg',
        });
        return ResponseBody.fromString(
          jsonEncode({
            'issue': {
              'id': 999,
              'project': {'id': 1, 'name': 'Punch'},
              'tracker': {'id': 1, 'name': 'FWD Punch'},
              'status': {'id': 1, 'name': 'New'},
              'priority': {'id': 4, 'name': 'B'},
              'author': {'id': 1, 'name': 'Tester'},
              'subject': 'Test issue',
              'custom_fields': [
                {'id': 7, 'name': 'As-found picture', 'value': '1234'},
              ],
            }
          }),
          201,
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

    final token =
        await client.uploadBytes(Uint8List.fromList([1, 2, 3]), 'defect.jpg');
    expect(token.token, '77.token');

    final created = await client.createIssue(
      fields: {'project_id': 1, 'subject': 'Test issue'},
      uploadedPhotos: [token],
      asFoundCfId: 7,
    );
    expect(created.id, 999);
    expect(recordedRequests, ['POST /uploads.json', 'POST /issues.json']);
  });

  test('extractInlineImageRefs and stripHtmlToText handle pasted clipboard journal images', () {
    const html =
        '<img style="width: 1440px;" src="clipboard-202610181443-9jhuq.jpg"><br><p>已整改完成</p>';
    final refs = extractInlineImageRefs(html);
    expect(refs, ['clipboard-202610181443-9jhuq.jpg']);
    expect(stripHtmlToText(html), '已整改完成');
  });

  test('explicit empty issue_custom_fields yields no CFs and puts photos into uploads', () {
    final proj = RedmineProject.fromJson({
      'id': 3,
      'identifier': 'quality',
      'name': '质量问题',
      'trackers': [
        {'id': 1, 'name': 'FWD Punch'}
      ],
      'issue_custom_fields': [],
    });
    expect(proj.hasExplicitCustomFieldList, isTrue);
    expect(proj.issueCustomFieldIds, isEmpty);

    final meta = RedmineMetadata(
      projects: [proj],
      customFields: const [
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
      ],
    );

    final scoped = meta.customFieldsForProjectAndTracker(
      projectId: 3,
      trackerId: 1,
    );
    expect(scoped, isEmpty);
    expect(findAsFoundPictureField(scoped), isNull);

    final body = RedmineApiClient.buildIssueMutationBody(
      fields: {'project_id': 3, 'subject': '无图片自定义字段项目'},
      uploadedPhotos: const [
        UploadedFileToken(token: '300.xyz', filename: 'site.jpg'),
      ],
      targetPhotoCfId: null,
    );
    final issue = body['issue'] as Map<String, dynamic>;
    expect(issue.containsKey('custom_fields'), isFalse);
    final uploads = issue['uploads'] as List<Map<String, dynamic>>;
    expect(uploads, hasLength(1));
    expect(uploads.first['token'], '300.xyz');
    expect(uploads.first['filename'], 'site.jpg');
  });

  test('createIssue retries custom_field_values then falls back to uploads, or throws if dropped', () async {
    var hasUploadsFallback = false;
    var dropCompletely = false;
    final recorded = <Map<String, dynamic>>[];

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path == '/issues.json' && opts.method == 'POST') {
        return ResponseBody.fromString(
          jsonEncode({
            'issue': {
              'id': 1005,
              'project': {'id': 1, 'name': 'Punch'},
              'tracker': {'id': 1, 'name': 'FWD Punch'},
              'status': {'id': 1, 'name': 'New'},
              'priority': {'id': 3, 'name': 'C'},
              'author': {'id': 1, 'name': 'Tester'},
              'subject': 'Fallback test',
              'custom_fields': [
                {'id': 7, 'name': 'As-found picture', 'value': ''},
              ],
              'attachments': [],
            }
          }),
          201,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues/1005.json' && opts.method == 'PUT') {
        final data = opts.data as Map<String, dynamic>;
        recorded.add(data);
        final issueBody = data['issue'] as Map<String, dynamic>;
        if (!dropCompletely && issueBody.containsKey('uploads')) {
          hasUploadsFallback = true;
        }
        return ResponseBody.fromString('', 204);
      }
      if (opts.path == '/issues/1005.json' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode({
            'issue': {
              'id': 1005,
              'project': {'id': 1, 'name': 'Punch'},
              'tracker': {'id': 1, 'name': 'FWD Punch'},
              'status': {'id': 1, 'name': 'New'},
              'priority': {'id': 3, 'name': 'C'},
              'author': {'id': 1, 'name': 'Tester'},
              'subject': 'Fallback test',
              'custom_fields': [
                {'id': 7, 'name': 'As-found picture', 'value': ''},
              ],
              'attachments': hasUploadsFallback
                  ? [
                      {
                        'id': 2001,
                        'filename': 'photo.jpg',
                        'content_type': 'image/jpeg',
                      }
                    ]
                  : [],
            }
          }),
          200,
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

    final created = await client.createIssue(
      fields: {'project_id': 1, 'subject': 'Fallback test'},
      uploadedPhotos: const [
        UploadedFileToken(token: '88.tok', filename: 'photo.jpg'),
      ],
      asFoundCfId: 7,
    );
    expect(created.attachments, hasLength(1));
    expect(recorded, hasLength(2));
    expect((recorded[0]['issue'] as Map).containsKey('custom_field_values'), isTrue);
    expect((recorded[1]['issue'] as Map).containsKey('uploads'), isTrue);

    hasUploadsFallback = false;
    dropCompletely = true;
    await expectLater(
      () => client.createIssue(
        fields: {'project_id': 1, 'subject': 'Drop test'},
        uploadedPhotos: const [
          UploadedFileToken(token: '88.tok', filename: 'photo.jpg'),
        ],
        asFoundCfId: 7,
      ),
      throwsA(isA<Exception>()),
    );
  });

  test('fetchAttachment parses /attachments/:id.json metadata', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path == '/attachments/1645.json') {
        return ResponseBody.fromString(
          jsonEncode({
            'attachment': {
              'id': 1645,
              'filename': 'IMG20261209144645.jpg',
              'filesize': 7544183,
              'content_type': 'image/jpeg',
              'content_url':
                  'https://example.test/attachments/download/1645/IMG20261209144645.jpg',
            }
          }),
          200,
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

    final att = await client.fetchAttachment(1645);
    expect(att, isNotNull);
    expect(att!.id, 1645);
    expect(att.filename, 'IMG20261209144645.jpg');
    expect(att.contentUrl, contains('/attachments/download/1645/'));
  });

  test('fetchProjectAssignees parses, deduplicates, and sorts memberships', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path.startsWith('/projects/1/memberships.json')) {
        return ResponseBody.fromString(
          jsonEncode({
            'memberships': [
              {
                'id': 1,
                'user': {'id': 7, 'name': '王晖'}
              },
              {
                'id': 2,
                'user': {'id': 7, 'name': '王晖'}
              },
              {
                'id': 3,
                'user': {'id': 5, 'name': 'Alice'}
              },
              {
                'id': 4,
                'group': {'id': 20, 'name': 'QC Team'}
              },
            ],
            'total_count': 4,
          }),
          200,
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

    final assignees = await client.fetchProjectAssignees(1);
    expect(assignees, hasLength(3));
    expect(assignees.map((a) => a.name).toList(), ['Alice', 'QC Team', '王晖']);
  });

  test('formatJournalDetail resolves attribute labels, statuses, users, CFs, and attachments', () {
    const meta = RedmineMetadata(
      statuses: [
        RedmineStatus(id: 1, name: 'New'),
        RedmineStatus(id: 7, name: 'Completed'),
      ],
      customFields: [
        RedmineCustomFieldDef(
          id: 9,
          name: 'Closed picture',
          fieldFormat: 'attachment',
        ),
      ],
    );
    const users = {18: 'FENG Haitao 冯海涛'};

    final due = formatJournalDetail(
      const RedmineJournalDetail(
        property: 'attr',
        name: 'due_date',
        oldValue: null,
        newValue: '2025-11-15',
      ),
      metadata: meta,
      userNamesById: users,
    );
    expect(due.fieldLabel, '计划完成日期');
    expect(due.description, '被设置为 2025-11-15');

    final assignee = formatJournalDetail(
      const RedmineJournalDetail(
        property: 'attr',
        name: 'assigned_to_id',
        oldValue: null,
        newValue: '18',
      ),
      metadata: meta,
      userNamesById: users,
    );
    expect(assignee.fieldLabel, '指派给');
    expect(assignee.description, '被设置为 FENG Haitao 冯海涛');

    final status = formatJournalDetail(
      const RedmineJournalDetail(
        property: 'attr',
        name: 'status_id',
        oldValue: '1',
        newValue: '7',
      ),
      metadata: meta,
      userNamesById: users,
    );
    expect(status.fieldLabel, '状态');
    expect(status.description, '从 New 变更为 Completed');

    final cfPic = formatJournalDetail(
      const RedmineJournalDetail(
        property: 'cf',
        name: '9',
        oldValue: '',
        newValue: '12002',
      ),
      metadata: meta,
      userNamesById: users,
    );
    expect(cfPic.fieldLabel, 'Closed picture');
    expect(cfPic.description, '已更新');
    expect(cfPic.attachmentId, 12002);

    final fileAdded = formatJournalDetail(
      const RedmineJournalDetail(
        property: 'attachment',
        name: '12005',
        oldValue: null,
        newValue: 'default (45).jpg',
      ),
      metadata: meta,
      userNamesById: users,
    );
    expect(fileAdded.fieldLabel, '文件');
    expect(fileAdded.description, 'default (45).jpg 已添加');
    expect(fileAdded.attachmentId, 12005);
  });

  test('createIssue throws RedmineValidationException on HTTP 422 with parsed errors', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path == '/issues.json' && opts.method == 'POST') {
        return ResponseBody.fromString(
          jsonEncode({
            'errors': ['Unit 不能为空字符', "Discipline can't be blank"],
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

    await expectLater(
      () => client.createIssue(fields: {'project_id': 1, 'subject': 'Test'}),
      throwsA(
        isA<RedmineValidationException>()
            .having((e) => e.statusCode, 'statusCode', 422)
            .having(
              (e) => e.errors,
              'errors',
              ['Unit 不能为空字符', "Discipline can't be blank"],
            ),
      ),
    );
  });

  test('extractRequiredFieldsFromErrors matches custom fields and core fields across languages', () {
    const cfs = [
      RedmineCustomFieldDef(id: 6, name: 'Unit', fieldFormat: 'list'),
      RedmineCustomFieldDef(id: 9, name: 'Discipline', fieldFormat: 'list'),
      RedmineCustomFieldDef(id: 12, name: 'Sub Unit', fieldFormat: 'string'),
    ];
    final learned = extractRequiredFieldsFromErrors(
      [
        'Unit 不能为空字符',
        "Sub Unit can't be blank",
        '指派给 不能為空字元',
        'Due date cannot be blank',
      ],
      cfs,
    );
    expect(learned.customFieldIds, containsAll([6, 12]));
    expect(learned.customFieldIds.contains(9), isFalse);
    expect(learned.coreFields, containsAll(['assigned_to_id', 'due_date']));
  });

  test('formatJournalDetail supports zhHant and English localizations', () {
    const meta = RedmineMetadata(
      statuses: [
        RedmineStatus(id: 1, name: 'New'),
        RedmineStatus(id: 7, name: 'Completed'),
      ],
    );
    const detail = RedmineJournalDetail(
      property: 'attr',
      name: 'status_id',
      oldValue: '1',
      newValue: '7',
    );

    final hant = formatJournalDetail(
      detail,
      metadata: meta,
      strings: const AppStrings(ResolvedLanguage.zhHant),
    );
    expect(hant.fieldLabel, '狀態');
    expect(hant.description, '從 New 變更為 Completed');

    final en = formatJournalDetail(
      detail,
      metadata: meta,
      strings: const AppStrings(ResolvedLanguage.en),
    );
    expect(en.fieldLabel, 'Status');
    expect(en.description, 'changed from New to Completed');
  });

  test('resolveAppLocale maps zh-CN, zh-TW/HK/Hant, en-US, and unsupported fallback', () {
    expect(
      resolveAppLocale([const Locale('zh', 'CN')], kSupportedAppLocales)
          .scriptCode,
      'Hans',
    );
    expect(
      resolveAppLocale([const Locale('zh', 'TW')], kSupportedAppLocales)
          .scriptCode,
      'Hant',
    );
    expect(
      resolveAppLocale(
        [const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')],
        kSupportedAppLocales,
      ).scriptCode,
      'Hant',
    );
    expect(
      resolveAppLocale([const Locale('en', 'US')], kSupportedAppLocales)
          .languageCode,
      'en',
    );
    expect(
      resolveAppLocale([const Locale('ja', 'JP')], kSupportedAppLocales)
          .scriptCode,
      'Hans',
    );
  });

  test('RedmineFormSchemaParser parses required selects, core fields, attachments, and detects login page', () {
    const loginHtml = '''
      <html><body>
        <form action="/shssbr/login" method="post">
          <input type="hidden" name="authenticity_token" value="tok_abc123" />
          <input type="text" name="username" id="username" />
          <input type="password" name="password" id="password" />
        </form>
      </body></html>
    ''';
    expect(RedmineFormSchemaParser.isLoginPage(loginHtml), isTrue);
    expect(RedmineFormSchemaParser.extractCsrfToken(loginHtml), 'tok_abc123');
    expect(RedmineFormSchemaParser.parseNewIssueForm(loginHtml), isNull);

    const formHtml = '''
      <form id="issue-form" action="/projects/2/issues" method="post">
        <p>
          <label for="issue_assigned_to_id">Assignee<span class="required"> *</span></label>
          <select id="issue_assigned_to_id" name="issue[assigned_to_id]"></select>
        </p>
        <p>
          <label for="issue_custom_field_values_6">Unit<span class="required"> *</span></label>
          <select name="issue[custom_field_values][6]" id="issue_custom_field_values_6" class="list_cf">
            <option value="">--- Please select ---</option>
            <option value="U100 &amp; Offsite">U100 &amp; Offsite</option>
            <option value="5401区域MCC">5401区域MCC</option>
          </select>
        </p>
        <p>
          <label for="issue_custom_field_values_11">Contractor<span class="required"> *</span></label>
          <select name="issue[custom_field_values][11]" id="issue_custom_field_values_11" class="list_cf">
            <option value=""></option>
            <option value="CTCI">CTCI</option>
            <option value="SubCon-A">SubCon-A</option>
          </select>
        </p>
        <p>
          <label for="issue_custom_field_values_7">As-found picture</label>
          <input type="file" name="issue[custom_field_values][7][file]" id="issue_custom_field_values_7" class="attachment_cf" />
        </p>
      </form>
    ''';

    final schema = RedmineFormSchemaParser.parseNewIssueForm(formHtml);
    expect(schema, isNotNull);
    expect(schema!.isAuthoritative, isTrue);
    expect(schema.requiredCoreFields, contains('assigned_to_id'));
    expect(schema.customFields, hasLength(3));

    final unit = schema.customFields[0];
    expect(unit.id, 6);
    expect(unit.name, 'Unit');
    expect(unit.isRequired, isTrue);
    expect(unit.isList, isTrue);
    expect(unit.allowCustomValue, isFalse);
    expect(unit.possibleValues.map((e) => e.value).toList(), [
      'U100 & Offsite',
      '5401区域MCC',
    ]);

    final contractor = schema.customFields[1];
    expect(contractor.id, 11);
    expect(contractor.name, 'Contractor');
    expect(contractor.isRequired, isTrue);
    expect(contractor.possibleValues.map((e) => e.value).toList(), [
      'CTCI',
      'SubCon-A',
    ]);

    final pic = schema.customFields[2];
    expect(pic.id, 7);
    expect(pic.isAttachment, isTrue);
  });

  test('fetchProjectFormSchema performs Basic Auth web login to fetch HTML form schema', () async {
    var loggedIn = false;
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path == '/projects/2/issues/new') {
        final cookie = opts.headers['Cookie']?.toString() ?? '';
        if (!loggedIn || !cookie.contains('_redmine_session=authed')) {
          return ResponseBody.fromString(
            '<form action="/login"><input name="username"><input name="password"></form>',
            200,
            headers: {
              Headers.contentTypeHeader: ['text/html']
            },
          );
        }
        return ResponseBody.fromString(
          '''
          <form id="issue-form">
            <label for="issue_custom_field_values_6">Unit<span class="required"> *</span></label>
            <select id="issue_custom_field_values_6" name="issue[custom_field_values][6]">
              <option value=""></option>
              <option value="Unit-A">Unit-A</option>
              <option value="Unit-B">Unit-B</option>
            </select>
          </form>
          ''',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html']
          },
        );
      }
      if (opts.path == '/login' && opts.method == 'GET') {
        return ResponseBody.fromString(
          '<form action="/login"><input type="hidden" name="authenticity_token" value="csrf_99" /></form>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
            'set-cookie': ['_redmine_session=prelogin; path=/; HttpOnly'],
          },
        );
      }
      if (opts.path == '/login' && opts.method == 'POST') {
        loggedIn = true;
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['/my/page'],
            'set-cookie': ['_redmine_session=authed; path=/; HttpOnly'],
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    final client = RedmineApiClient(
      const ServerConnection(
        id: 's1',
        name: 'NonAdmin',
        baseUrl: 'https://example.test',
        authType: ServerAuthType.basic,
        username: 'inspector',
        password: 'pw',
      ),
      dioOverride: dio,
    );

    final schema = await client.fetchProjectFormSchema(projectId: 2, trackerId: 4);
    expect(schema.isAuthoritative, isTrue);
    expect(schema.customFields, hasLength(1));
    expect(schema.customFields.first.name, 'Unit');
    expect(schema.customFields.first.isRequired, isTrue);
    expect(
      schema.customFields.first.possibleValues.map((v) => v.value).toList(),
      ['Unit-A', 'Unit-B'],
    );
  });

  test('fetchProjectFormSchema performs Web mode Basic Auth login using browser cookies and extracts inline scripts', () async {
    var browserLoggedIn = false;
    final dio = Dio(BaseOptions(baseUrl: 'https://web.test/redmine-proxy'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      // Browsers forbid JS from setting Cookie header manually
      expect(opts.headers.containsKey('Cookie'), isFalse);

      if (opts.path == '/projects/2/issues/new') {
        if (!browserLoggedIn) {
          return ResponseBody.fromString(
            '<form action="/login"><input name="username"><input name="password"></form>',
            200,
            headers: {
              Headers.contentTypeHeader: ['text/html'],
            },
          );
        }
        return ResponseBody.fromString(
          '''
          <form id="issue-form">
            <label for="issue_custom_field_values_9">Sub Sys No.<span class="required"> *</span></label>
            <select id="issue_custom_field_values_9" name="issue[custom_field_values][9]">
              <option value=""></option>
              <option value="SS-01">SS-01</option>
            </select>
            <script>
              \$(function() {
                \$('#issue_custom_field_values_11').prop('readonly', true);
              });
            </script>
          </form>
          ''',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        );
      }
      if (opts.path == '/login' && opts.method == 'GET') {
        return ResponseBody.fromString(
          '<form action="/login"><input type="hidden" name="authenticity_token" value="web_csrf_1" /></form>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        );
      }
      if (opts.path == '/login' && opts.method == 'POST') {
        expect(opts.followRedirects, isTrue);
        browserLoggedIn = true;
        // Browser transparently follows 302 and returns 200 non-login page without exposing Set-Cookie
        return ResponseBody.fromString(
          '<html><body><div id="my-page">My Page</div></body></html>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html'],
          },
        );
      }
      return ResponseBody.fromString('{}', 404);
    });

    final client = RedmineApiClient(
      const ServerConnection(
        id: 's1',
        name: 'WebNonAdmin',
        baseUrl: 'https://example.test',
        authType: ServerAuthType.basic,
        username: 'inspector',
        password: 'pw',
      ),
      dioOverride: dio,
      isWebOverride: true,
    );

    final schema = await client.fetchProjectFormSchema(projectId: 2, trackerId: 4);
    expect(schema.isAuthoritative, isTrue);
    expect(schema.customFields, hasLength(1));
    expect(schema.customFields.first.name, 'Sub Sys No.');
    expect(schema.inlineScripts, hasLength(1));
    expect(schema.inlineScripts.first, contains('issue_custom_field_values_11'));
  });

  test('fetchProjectFormSchema falls back to project issues aggregation when HTML redirects to login', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path == '/projects/2/issues/new') {
        return ResponseBody.fromString(
          '<form action="/login"><input name="username"><input name="password"></form>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html']
          },
        );
      }
      if (opts.path == '/projects/2/issues.json') {
        return ResponseBody.fromString(
          jsonEncode({
            'issues': [
              {
                'id': 10,
                'custom_fields': [
                  {'id': 6, 'name': 'Unit', 'value': 'Area-2'},
                  {'id': 11, 'name': 'Contractor', 'value': 'ABC Corp'},
                ],
              },
              {
                'id': 11,
                'custom_fields': [
                  {'id': 6, 'name': 'Unit', 'value': 'Area-1'},
                  {'id': 11, 'name': 'Contractor', 'value': 'XYZ Ltd'},
                ],
              },
            ],
          }),
          200,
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
        name: 'ApiKeyUser',
        baseUrl: 'https://example.test',
        authType: ServerAuthType.apiKey,
        apiKey: 'non_admin_key',
      ),
      dioOverride: dio,
    );

    final schema = await client.fetchProjectFormSchema(projectId: 2, trackerId: 4);
    expect(schema.isAuthoritative, isFalse);
    expect(schema.customFields, hasLength(2));
    final unit = schema.customFields.firstWhere((c) => c.id == 6);
    expect(unit.isList, isTrue);
    expect(unit.allowCustomValue, isTrue);
    expect(unit.possibleValues.map((e) => e.value).toList(), ['Area-1', 'Area-2']);

    final merged = mergeCustomFieldsWithSchema(
      const [
        RedmineCustomFieldDef(id: 6, name: 'Unit', fieldFormat: 'string'),
        RedmineCustomFieldDef(
          id: 7,
          name: 'As-found picture',
          fieldFormat: 'attachment',
        ),
      ],
      schema,
    );
    final mergedUnit = merged.firstWhere((c) => c.id == 6);
    expect(mergedUnit.isList, isTrue);
    expect(mergedUnit.allowCustomValue, isTrue);
    expect(mergedUnit.possibleValues.map((e) => e.value), ['Area-1', 'Area-2']);
    expect(merged.any((c) => c.id == 7 && c.isAttachment), isTrue);
  });

  test('fetchMyIssuesSummary aggregates assigned/reported open & closed counts and fetchIssues passes user filters', () async {
    final recordedParams = <Map<String, dynamic>>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path == '/users/current.json') {
        return ResponseBody.fromString(
          jsonEncode({
            'user': {'id': 42, 'login': 'wanghui', 'firstname': 'Hui', 'lastname': 'Wang'}
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues.json' || opts.path == '/projects/5/issues.json') {
        recordedParams.add({
          'path': opts.path,
          ...opts.queryParameters,
        });
        final assigned = opts.queryParameters['assigned_to_id'];
        final author = opts.queryParameters['author_id'];
        final status = opts.queryParameters['status_id'];
        var total = 0;
        if (assigned == '42' && status == 'open') total = 3;
        if (assigned == '42' && status == 'closed') total = 5;
        if (author == '42' && status == 'open') total = 2;
        if (author == '42' && status == 'closed') total = 4;
        return ResponseBody.fromString(
          jsonEncode({
            'issues': [],
            'total_count': total,
            'offset': 0,
            'limit': 1,
          }),
          200,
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
        apiKey: 'k',
      ),
      dioOverride: dio,
    );

    final summary = await client.fetchMyIssuesSummary();
    expect(summary.resolvedUserId, 42);
    expect(summary.assignedOpen, 3);
    expect(summary.assignedClosed, 5);
    expect(summary.assignedTotal, 8);
    expect(summary.reportedOpen, 2);
    expect(summary.reportedClosed, 4);
    expect(summary.reportedTotal, 6);

    await client.fetchIssues(
      const IssueFilter(projectId: 5, statusId: 'closed', authorId: '42'),
    );
    expect(
      recordedParams.last,
      containsPair('path', '/projects/5/issues.json'),
    );
    expect(recordedParams.last['author_id'], '42');
    expect(recordedParams.last['status_id'], 'closed');

    // Date range filters apply cleanly to both fetchMyIssuesSummary and fetchIssues
    recordedParams.clear();
    await client.fetchMyIssuesSummary(
      dateFilterField: IssueDateFilterField.createdOn,
      dateFrom: '2026-12-12',
      dateTo: '2026-12-18',
    );
    for (final call in recordedParams) {
      expect(call['created_on'], '><2026-12-12|2026-12-18');
    }

    await client.fetchIssues(
      const IssueFilter(
        dateFilterField: IssueDateFilterField.dueDate,
        dateFrom: '2026-12-01',
        dateTo: '2026-12-31',
      ),
    );
    expect(recordedParams.last['due_date'], '><2026-12-01|2026-12-31');

    expect(buildRedmineDateRangeParam('2026-12-01', null), '>=2026-12-01');
    expect(buildRedmineDateRangeParam(null, '2026-12-31'), '<=2026-12-31');
    expect(formatLocalDateOnly('2026-12-27'), '2026-12-27');
    expect(formatLocalDateOnly(''), '-');
    expect(formatLocalDateOnly('   '), '-');
    expect(
      formatLocalDateOnly('2026-12-13T14:51:00Z'),
      RegExp(r'^\d{4}-\d{2}-\d{2}$').stringMatch(
        formatLocalDateOnly('2026-12-13T14:51:00Z'),
      ),
    );
    expect(formatLocalDateTimeOrDate('2026-12-27'), '2026-12-27');
    expect(formatLocalDateTimeOrDate(''), '-');
    expect(formatLocalDateTimeOrDate('   '), '-');
    expect(
      formatLocalDateTimeOrDate('2026-12-13T14:51:00Z'),
      matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')),
    );
    expect(
      formatLocalDateTimeOrDate('2026-12-27T08:30:00Z'),
      matches(RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')),
    );
  });

  test('RedmineFormSchemaParser.parseIssuePagePermissions mirrors web edit/delete/notes and avoids attachment icon-del false positives', () {
    const fullEditDeleteHtml = '''
      <div class="contextual">
        <a class="icon icon-edit" href="/shssbr/issues/42/edit">编辑</a>
        <a data-confirm="确定删除？" class="icon icon-del" rel="nofollow" data-method="delete" href="/shssbr/issues/42">删除</a>
      </div>
      <div class="issue tracker-1 status-1">
        <div class="attachments">
          <a class="icon-only icon-del" data-method="delete" href="/shssbr/attachments/999">Delete</a>
        </div>
      </div>
      <div id="update">
        <form id="issue-form" action="/shssbr/issues/42" method="post">
          <div id="all_attributes">
            <input id="issue_subject" name="issue[subject]" value="Test" />
            <select id="issue_status_id" name="issue[status_id]">
              <option value="1" selected="selected">New</option>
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
      </div>
    ''';
    final full = RedmineFormSchemaParser.parseIssuePagePermissions(
      fullEditDeleteHtml,
      42,
    );
    expect(full, isNotNull);
    expect(full!.canEdit, isTrue);
    expect(full.canDelete, isTrue);
    expect(full.canAddNotes, isTrue);
    expect(full.isAuthoritative, isTrue);
    expect(full.allowedStatuses.map((s) => s.id).toList(), [1, 7]);
    expect(full.editFormSchema, isNotNull);
    expect(full.editFormSchema!.customFields.single.name, 'Unit');
    expect(full.editFormSchema!.customFields.single.isRequired, isTrue);

    // Edit-only user with an attachment delete button must NOT have issue delete permission
    const editOnlyHtml = '''
      <div class="contextual">
        <a class="icon icon-edit" href="/shssbr/issues/42/edit">编辑</a>
      </div>
      <div class="issue issue-42">
        <a class="icon icon-del" data-method="delete" href="/shssbr/attachments/999">删除附件</a>
      </div>
      <form id="issue-form" action="/shssbr/issues/42" method="post">
        <div id="all_attributes">
          <input id="issue_subject" name="issue[subject]" />
        </div>
      </form>
    ''';
    final editOnly = RedmineFormSchemaParser.parseIssuePagePermissions(
      editOnlyHtml,
      42,
    );
    expect(editOnly, isNotNull);
    expect(editOnly!.canEdit, isTrue);
    expect(editOnly.canDelete, isFalse);

    // Notes-only user (add_issue_notes without edit_issues)
    const notesOnlyHtml = '''
      <div class="contextual">
        <a class="icon icon-edit" href="/issues/42/edit">编辑</a>
      </div>
      <div class="issue issue-42"></div>
      <form id="issue-form" action="/issues/42" method="post">
        <textarea id="issue_notes" name="issue[notes]"></textarea>
      </form>
    ''';
    final notesOnly = RedmineFormSchemaParser.parseIssuePagePermissions(
      notesOnlyHtml,
      42,
    );
    expect(notesOnly, isNotNull);
    expect(notesOnly!.canEdit, isFalse);
    expect(notesOnly.canAddNotes, isTrue);
    expect(notesOnly.canDelete, isFalse);

    // Read-only user
    const readOnlyHtml = '''
      <div class="contextual">
        <a class="icon icon-fav-off" href="/issues/42/watchers">跟踪</a>
      </div>
      <div class="issue issue-42"><h2>Subject</h2></div>
    ''';
    final readOnly = RedmineFormSchemaParser.parseIssuePagePermissions(
      readOnlyHtml,
      42,
    );
    expect(readOnly, isNotNull);
    expect(readOnly!.canEdit, isFalse);
    expect(readOnly.canAddNotes, isFalse);
    expect(readOnly.canDelete, isFalse);
  });

  test('fetchIssuePermissions handles Basic Auth auto-login, API Key fallback, admin guarantee, and deleteIssue sends DELETE', () async {
    const sampleIssue = RedmineIssue(
      id: 42,
      project: RedmineIdName(id: 2, name: 'HSE'),
      tracker: RedmineIdName(id: 1, name: 'Finding'),
      status: RedmineStatus(id: 1, name: 'New'),
      priority: RedmineIdName(id: 2, name: 'D'),
      author: RedmineIdName(id: 9, name: 'Alice'),
      subject: 'Test',
    );

    // 1. Basic Auth: redirects to login first, then returns read-only web page
    var loginCount = 0;
    var deletedIssueId = 0;
    final basicDio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    basicDio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path == '/issues/42' && opts.method == 'GET') {
        final cookie = opts.headers['Cookie']?.toString() ?? '';
        if (!cookie.contains('_redmine_session=ok')) {
          return ResponseBody.fromString(
            '<form action="/login" method="post"><input name="username"/><input name="password"/></form>',
            200,
          );
        }
        return ResponseBody.fromString(
          '<div class="issue issue-42"></div><a class="icon icon-edit" href="/issues/42/edit">Edit</a><form id="issue-form"><div id="all_attributes"><input id="issue_subject"/></div></form>',
          200,
        );
      }
      if (opts.path == '/login' && opts.method == 'GET') {
        return ResponseBody.fromString(
          '<form action="/login"><input name="authenticity_token" value="csrf42" /></form>',
          200,
          headers: {
            'set-cookie': ['_redmine_session=pre; path=/']
          },
        );
      }
      if (opts.path == '/login' && opts.method == 'POST') {
        loginCount++;
        return ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['/'],
            'set-cookie': ['_redmine_session=ok; path=/']
          },
        );
      }
      if (opts.path == '/issues/42.json' && opts.method == 'DELETE') {
        deletedIssueId = 42;
        return ResponseBody.fromString('', 204);
      }
      return ResponseBody.fromString('', 404);
    });

    final basicClient = RedmineApiClient(
      const ServerConnection(
        id: 's-basic',
        name: 'Basic',
        baseUrl: 'https://example.test',
        authType: ServerAuthType.basic,
        username: 'bob',
        password: 'pw',
      ),
      dioOverride: basicDio,
    );

    final perms = await basicClient.fetchIssuePermissions(
      sampleIssue,
      currentUser: const RedmineUser(id: 18, login: 'bob', admin: false),
    );
    expect(loginCount, 1);
    expect(perms.isAuthoritative, isTrue);
    expect(perms.canEdit, isTrue);
    expect(perms.canDelete, isFalse);

    await basicClient.deleteIssue(42);
    expect(deletedIssueId, 42);

    // 2. API Key server blocking HTML -> non-admin falls back to canEdit=true, canDelete=false; admin gets both
    final keyDio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    keyDio.httpClientAdapter = _StubAdapter((opts) async {
      return ResponseBody.fromString(
        '<form action="/login" method="post"><input name="username"/><input name="password"/></form>',
        200,
      );
    });
    final keyClient = RedmineApiClient(
      const ServerConnection(
        id: 's-key',
        name: 'Key',
        baseUrl: 'https://example.test',
        apiKey: 'secret',
      ),
      dioOverride: keyDio,
    );

    final nonAdminFallback = await keyClient.fetchIssuePermissions(
      sampleIssue,
      currentUser: const RedmineUser(id: 18, login: 'bob', admin: false),
    );
    expect(nonAdminFallback.isAuthoritative, isFalse);
    expect(nonAdminFallback.canEdit, isTrue);
    expect(nonAdminFallback.canDelete, isFalse);

    final adminFallback = await keyClient.fetchIssuePermissions(
      sampleIssue,
      currentUser: const RedmineUser(id: 1, login: 'admin', admin: true),
    );
    expect(adminFallback.isAuthoritative, isTrue);
    expect(adminFallback.canEdit, isTrue);
    expect(adminFallback.canDelete, isTrue);
  });

  test('fetchIssues scans server pages with true cursor on keyword search without duplicating #973 and forwards sort params', () async {
    // 27 server issues: index 0 is #1009 (Unit: 5402成品仓库), index 24 is #973 (subject + Unit)
    final all27 = List.generate(27, (idx) {
      final id = 1009 - idx;
      if (idx == 0) {
        return {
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
        };
      }
      if (idx == 24) {
        return {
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
        };
      }
      return {
        'id': id,
        'project': {'id': 2, 'name': 'HSE Finding'},
        'tracker': {'id': 1, 'name': 'Finding'},
        'status': {'id': 1, 'name': 'New'},
        'priority': {'id': 2, 'name': 'D'},
        'author': {'id': 1, 'name': 'Alice'},
        'subject': '常规巡检项 #$id',
        'description': '',
        'custom_fields': [
          {'id': 6, 'name': 'Unit', 'value': 'U100'},
        ],
        'attachments': [],
      };
    });

    final recordedSorts = <String>[];
    final recordedOffsets = <int>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _StubAdapter((opts) async {
      if (opts.path == '/projects/2/issues.json') {
        final sort = opts.queryParameters['sort']?.toString() ?? '';
        final offset = (opts.queryParameters['offset'] as num?)?.toInt() ?? 0;
        final limit = (opts.queryParameters['limit'] as num?)?.toInt() ?? 25;
        recordedSorts.add(sort);
        recordedOffsets.add(offset);

        final ordered = !sort.endsWith(':desc')
            ? all27.reversed.toList()
            : List<Map<String, dynamic>>.from(all27);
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

    final client = RedmineApiClient(
      const ServerConnection(
        id: 's1',
        name: 'Test',
        baseUrl: 'https://example.test',
        apiKey: 'k',
      ),
      dioOverride: dio,
    );

    // 1. Default batch size (100) scans all 27 issues in one pass -> finds #1009 & #973, hasMore=false
    final fullSearch = await client.fetchIssues(
      const IssueFilter(
        projectId: 2,
        statusId: 'open',
        searchQuery: '成品仓库',
        sortField: IssueSortField.id,
        sortDescending: true,
      ),
    );
    expect(fullSearch.isSearchFiltered, isTrue);
    expect(fullSearch.issues.map((i) => i.id).toList(), [1009, 973]);
    expect(fullSearch.hasMore, isFalse);
    expect(fullSearch.nextServerOffset, 27);
    expect(recordedSorts.last, 'id:desc');

    // 2. Multi-page scan with small batch size advances true server cursor (0 -> 10 -> 20 -> 27), zero duplicates
    recordedOffsets.clear();
    final page1 = await client.fetchIssues(
      const IssueFilter(
        projectId: 2,
        statusId: 'open',
        searchQuery: '成品仓库',
        sortField: IssueSortField.dueDate,
        sortDescending: false,
      ),
      offset: 0,
      limit: 25,
      searchScanBatchSize: 10,
      maxSearchScanBatches: 2,
    );
    expect(recordedSorts.last, 'due_date');
    expect(recordedOffsets, [0, 10]);
    expect(page1.nextServerOffset, 20);
    expect(page1.hasMore, isTrue);

    final page2 = await client.fetchIssues(
      const IssueFilter(
        projectId: 2,
        statusId: 'open',
        searchQuery: '成品仓库',
        sortField: IssueSortField.dueDate,
        sortDescending: false,
      ),
      offset: page1.nextServerOffset,
      limit: 25,
      searchScanBatchSize: 10,
      maxSearchScanBatches: 2,
    );
    expect(page2.nextServerOffset, 27);
    expect(page2.hasMore, isFalse);

    final allMatchedIds = [
      ...page1.issues.map((i) => i.id),
      ...page2.issues.map((i) => i.id),
    ];
    expect(allMatchedIds.toSet(), {1009, 973});
    expect(allMatchedIds.length, 2);
  });

  test('resolveEffectiveEndpoint routes external Web URLs through /redmine-proxy with X-Redmine-Target', () {
    final native = RedmineApiClient.resolveEffectiveEndpoint(
      'https://redmine.example.com/project',
      isWeb: false,
      webOrigin: 'https://pwa.example.com',
    );
    expect(native.baseUrl, 'https://redmine.example.com/project');
    expect(native.proxyTargetHeader, isNull);

    final webExternal = RedmineApiClient.resolveEffectiveEndpoint(
      'https://redmine.example.com/project',
      isWeb: true,
      webOrigin: 'https://pwa.example.com',
    );
    expect(webExternal.baseUrl, 'https://pwa.example.com/redmine-proxy');
    expect(webExternal.proxyTargetHeader, 'https://redmine.example.com/project');

    final webSameOrigin = RedmineApiClient.resolveEffectiveEndpoint(
      'https://pwa.example.com/redmine',
      isWeb: true,
      webOrigin: 'https://pwa.example.com',
    );
    expect(webSameOrigin.baseUrl, 'https://pwa.example.com/redmine');
    expect(webSameOrigin.proxyTargetHeader, isNull);

    final webExplicitProxy = RedmineApiClient.resolveEffectiveEndpoint(
      'https://pwa.example.com/redmine-proxy/extra',
      isWeb: true,
      webOrigin: 'https://pwa.example.com',
    );
    expect(webExplicitProxy.baseUrl, 'https://pwa.example.com/redmine-proxy');
    expect(webExplicitProxy.proxyTargetHeader, isNull);
  });

  test('resolveAttachmentRequestPath strips same-host sub-path on Web while preserving sibling prefixes and queries', () {
    expect(
      RedmineApiClient.resolveAttachmentRequestPath(
        '/attachments/download/12/a.jpg',
        normalizedBaseUrl: 'https://redmine.example.com/sub',
        isWeb: false,
      ),
      'https://redmine.example.com/sub/attachments/download/12/a.jpg',
    );

    expect(
      RedmineApiClient.resolveAttachmentRequestPath(
        'attachments/download/12/a.jpg',
        normalizedBaseUrl: 'https://redmine.example.com/sub',
        isWeb: true,
      ),
      '/attachments/download/12/a.jpg',
    );

    expect(
      RedmineApiClient.resolveAttachmentRequestPath(
        'https://redmine.example.com/sub/attachments/download/12/a.jpg?key=abc',
        normalizedBaseUrl: 'https://redmine.example.com/sub',
        isWeb: true,
      ),
      '/attachments/download/12/a.jpg?key=abc',
    );

    expect(
      RedmineApiClient.resolveAttachmentRequestPath(
        'https://redmine.example.com/sub-other/attachments/12/a.jpg',
        normalizedBaseUrl: 'https://redmine.example.com/sub',
        isWeb: true,
      ),
      '/sub-other/attachments/12/a.jpg',
    );

    expect(
      RedmineApiClient.resolveAttachmentRequestPath(
        'https://cdn.other.test/files/12.jpg',
        normalizedBaseUrl: 'https://redmine.example.com/sub',
        isWeb: true,
      ),
      'https://cdn.other.test/files/12.jpg',
    );

    expect(
      RedmineApiClient.resolveAttachmentRequestPath(
        'https://redmine.example.com/sub/attachments/download/12/Screenshot 2026-12-11 112852.png',
        normalizedBaseUrl: 'https://redmine.example.com/sub',
        isWeb: true,
      ),
      '/attachments/download/12/Screenshot%202026-12-11%20112852.png',
    );

    expect(
      RedmineApiClient.resolveAttachmentRequestPath(
        'https://redmine.example.com/sub/attachments/download/12/Screenshot%202026-12-11%20112852.png',
        normalizedBaseUrl: 'https://redmine.example.com/sub',
        isWeb: true,
      ),
      '/attachments/download/12/Screenshot%202026-12-11%20112852.png',
    );
  });

  test('IssueFilter.sortParam follows Redmine REST spec (no :asc suffix)', () {
    expect(
      const IssueFilter(
        sortField: IssueSortField.updatedOn,
        sortDescending: true,
      ).sortParam,
      'updated_on:desc',
    );
    expect(
      const IssueFilter(
        sortField: IssueSortField.updatedOn,
        sortDescending: false,
      ).sortParam,
      'updated_on',
    );
    expect(
      const IssueFilter(
        sortField: IssueSortField.id,
        sortDescending: false,
      ).sortParam,
      'id',
    );
  });

  test('sortIssuesLocally sorts by updatedOn, createdOn, dueDate (empty last), priority, and id', () {
    RedmineIssue makeIssue(
      int id, {
      String updatedOn = '',
      String createdOn = '',
      String dueDate = '',
      int priorityId = 1,
    }) {
      return RedmineIssue(
        id: id,
        project: const RedmineIdName(id: 1, name: 'P'),
        tracker: const RedmineIdName(id: 1, name: 'T'),
        status: const RedmineStatus(id: 1, name: 'New'),
        priority: RedmineIdName(id: priorityId, name: 'P$priorityId'),
        author: const RedmineIdName(id: 1, name: 'A'),
        subject: 'Issue #$id',
        updatedOn: updatedOn,
        createdOn: createdOn,
        dueDate: dueDate,
      );
    }

    final issues = [
      makeIssue(
        1031,
        updatedOn: '2026-12-17T08:00:00Z',
        createdOn: '2026-12-17T08:00:00Z',
        dueDate: '2026-12-20',
        priorityId: 10,
      ),
      makeIssue(
        1029,
        updatedOn: '2026-12-17T07:00:00Z',
        createdOn: '2026-12-17T07:00:00Z',
        dueDate: '',
        priorityId: 30,
      ),
      makeIssue(
        1027,
        updatedOn: '2026-12-17T15:35:00Z',
        createdOn: '2026-12-17T06:00:00Z',
        dueDate: '2026-12-18',
        priorityId: 20,
      ),
      makeIssue(
        1026,
        updatedOn: '2026-12-17T05:00:00Z',
        createdOn: '2026-12-17T05:00:00Z',
        dueDate: '2026-12-19',
        priorityId: 10,
      ),
    ];

    expect(
      sortIssuesLocally(
        issues,
        sortField: IssueSortField.updatedOn,
        sortDescending: true,
      ).map((e) => e.id).toList(),
      [1027, 1031, 1029, 1026],
    );
    expect(
      sortIssuesLocally(
        issues,
        sortField: IssueSortField.updatedOn,
        sortDescending: false,
      ).map((e) => e.id).toList(),
      [1026, 1029, 1031, 1027],
    );
    expect(
      sortIssuesLocally(
        issues,
        sortField: IssueSortField.createdOn,
        sortDescending: false,
      ).map((e) => e.id).toList(),
      [1026, 1027, 1029, 1031],
    );
    // Empty dueDate stays at the end in both asc and desc
    expect(
      sortIssuesLocally(
        issues,
        sortField: IssueSortField.dueDate,
        sortDescending: false,
      ).map((e) => e.id).toList(),
      [1027, 1026, 1031, 1029],
    );
    expect(
      sortIssuesLocally(
        issues,
        sortField: IssueSortField.dueDate,
        sortDescending: true,
      ).map((e) => e.id).toList(),
      [1031, 1026, 1027, 1029],
    );
    // Priority uses metadata priority order when provided
    const metaPriorities = [
      RedminePriority(id: 30, name: 'Low'),
      RedminePriority(id: 20, name: 'Normal'),
      RedminePriority(id: 10, name: 'High'),
    ];
    expect(
      sortIssuesLocally(
        issues,
        sortField: IssueSortField.priority,
        sortDescending: true,
        priorities: metaPriorities,
      ).map((e) => e.id).toList(),
      [1031, 1026, 1027, 1029],
    );
  });

  test('RedmineIssue.effectiveUpdatedOn and sortIssuesLocally consider latest attachment and journal timestamps', () {
    const issue1031 = RedmineIssue(
      id: 1031,
      project: RedmineIdName(id: 2, name: 'HSE Finding'),
      tracker: RedmineIdName(id: 1, name: 'Finding'),
      status: RedmineStatus(id: 1, name: 'New'),
      priority: RedmineIdName(id: 2, name: 'D'),
      author: RedmineIdName(id: 1, name: 'A'),
      subject: '成品仓库西侧卫生垃圾清理',
      updatedOn: '2026-12-17T02:13:00Z',
    );
    const issue1027 = RedmineIssue(
      id: 1027,
      project: RedmineIdName(id: 2, name: 'HSE Finding'),
      tracker: RedmineIdName(id: 1, name: 'Finding'),
      status: RedmineStatus(id: 1, name: 'New'),
      priority: RedmineIdName(id: 2, name: 'D'),
      author: RedmineIdName(id: 1, name: 'A'),
      subject: '冷冻区内垃圾清理',
      updatedOn: '2026-12-17T01:33:00Z',
      attachments: [
        RedmineAttachment(
          id: 1,
          filename: 'as_found.jpg',
          createdOn: '2026-12-17T01:33:00Z',
        ),
        RedmineAttachment(
          id: 2,
          filename: 'photo_later.jpg',
          createdOn: '2026-12-17T07:35:00Z',
        ),
      ],
    );
    const issueWithJournal = RedmineIssue(
      id: 1026,
      project: RedmineIdName(id: 2, name: 'HSE Finding'),
      tracker: RedmineIdName(id: 1, name: 'Finding'),
      status: RedmineStatus(id: 1, name: 'New'),
      priority: RedmineIdName(id: 2, name: 'D'),
      author: RedmineIdName(id: 1, name: 'A'),
      subject: '纯化区东侧垃圾清理',
      updatedOn: '2026-12-17T00:42:00Z',
      journals: [
        RedmineJournal(
          id: 10,
          createdOn: '2026-12-17T08:00:00Z',
        ),
      ],
    );

    expect(issue1031.effectiveUpdatedOn, '2026-12-17T02:13:00Z');
    expect(issue1027.effectiveUpdatedOn, '2026-12-17T07:35:00Z');
    expect(issueWithJournal.effectiveUpdatedOn, '2026-12-17T08:00:00Z');

    expect(
      sortIssuesLocally(
        [issue1031, issue1027, issueWithJournal],
        sortField: IssueSortField.updatedOn,
        sortDescending: true,
      ).map((e) => e.id).toList(),
      [1026, 1027, 1031],
    );
    expect(
      sortIssuesLocally(
        [issue1031, issue1027],
        sortField: IssueSortField.updatedOn,
        sortDescending: true,
      ).map((e) => e.id).toList(),
      [1027, 1031],
    );
  });

  test('getMetadata(requireAuthenticatedUser: true) detects anonymous fallback, 403/401 REST API failures, and valid auth', () async {
    const server = ServerConnection(
      id: 'srv-auth',
      name: 'Redmine 7',
      baseUrl: 'https://redmine7.test',
      authType: ServerAuthType.basic,
      username: 'admin',
      password: 'secret',
    );

    ResponseBody jsonResp(Object body, [int status = 200]) =>
        ResponseBody.fromString(
          jsonEncode(body),
          status,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );

    // 1. Public site with REST API disabled: /projects.json -> 200, /users/current.json -> 403
    final dioPublicDisabled = Dio(BaseOptions(baseUrl: server.baseUrl))
      ..httpClientAdapter = _StubAdapter((opts) async {
        if (opts.path == '/users/current.json') {
          return ResponseBody.fromString('Forbidden', 403);
        }
        if (opts.path == '/projects.json') {
          return jsonResp({
            'projects': [
              {'id': 1, 'identifier': 'fwd', 'name': 'Fwd'}
            ]
          });
        }
        return jsonResp({});
      });
    final clientPublicDisabled =
        RedmineApiClient(server, dioOverride: dioPublicDisabled);
    await expectLater(
      clientPublicDisabled.getMetadata(requireAuthenticatedUser: true),
      throwsA(
        isA<RedmineAuthVerificationException>()
            .having(
              (e) => e.issue,
              'issue',
              RedmineAuthVerificationIssue.anonymousFallback,
            )
            .having((e) => e.statusCode, 'statusCode', 403),
      ),
    );

    // 2. /users/current.json returns anonymous user (empty login) -> rejected in strict mode, null in normal mode
    final dioAnonUser = Dio(BaseOptions(baseUrl: server.baseUrl))
      ..httpClientAdapter = _StubAdapter((opts) async {
        if (opts.path == '/users/current.json') {
          return jsonResp({
            'user': {'id': 2, 'login': '', 'lastname': 'Anonymous'}
          });
        }
        if (opts.path == '/projects.json') {
          return jsonResp({'projects': []});
        }
        if (opts.path == '/trackers.json') {
          return jsonResp({'trackers': []});
        }
        if (opts.path == '/issue_statuses.json') {
          return jsonResp({'issue_statuses': []});
        }
        if (opts.path == '/enumerations/issue_priorities.json') {
          return jsonResp({'issue_priorities': []});
        }
        return jsonResp({});
      });
    final clientAnonUser = RedmineApiClient(server, dioOverride: dioAnonUser);
    await expectLater(
      clientAnonUser.getMetadata(requireAuthenticatedUser: true),
      throwsA(
        isA<RedmineAuthVerificationException>().having(
          (e) => e.issue,
          'issue',
          RedmineAuthVerificationIssue.anonymousFallback,
        ),
      ),
    );
    final normalMeta = await clientAnonUser.getMetadata();
    expect(normalMeta.user, isNull);

    // 3. Login-required site with REST API disabled: both 403 -> forbidden
    final dioAll403 = Dio(BaseOptions(baseUrl: server.baseUrl))
      ..httpClientAdapter = _StubAdapter((opts) async {
        return ResponseBody.fromString('Forbidden', 403);
      });
    await expectLater(
      RedmineApiClient(server, dioOverride: dioAll403)
          .getMetadata(requireAuthenticatedUser: true),
      throwsA(
        isA<RedmineAuthVerificationException>().having(
          (e) => e.issue,
          'issue',
          RedmineAuthVerificationIssue.forbidden,
        ),
      ),
    );

    // 4. Both 401 -> unauthorized
    final dioAll401 = Dio(BaseOptions(baseUrl: server.baseUrl))
      ..httpClientAdapter = _StubAdapter((opts) async {
        return ResponseBody.fromString('Unauthorized', 401);
      });
    await expectLater(
      RedmineApiClient(server, dioOverride: dioAll401)
          .getMetadata(requireAuthenticatedUser: true),
      throwsA(
        isA<RedmineAuthVerificationException>().having(
          (e) => e.issue,
          'issue',
          RedmineAuthVerificationIssue.unauthorized,
        ),
      ),
    );

    // 5. Wrong path (404 on both) -> preserves DioException 404
    final dioAll404 = Dio(BaseOptions(baseUrl: server.baseUrl))
      ..httpClientAdapter = _StubAdapter((opts) async {
        return ResponseBody.fromString('Not Found', 404);
      });
    await expectLater(
      RedmineApiClient(server, dioOverride: dioAll404)
          .getMetadata(requireAuthenticatedUser: true),
      throwsA(
        isA<DioException>()
            .having((e) => e.response?.statusCode, 'statusCode', 404),
      ),
    );

    // 6. Valid authenticated admin -> succeeds
    final dioValid = Dio(BaseOptions(baseUrl: server.baseUrl))
      ..httpClientAdapter = _StubAdapter((opts) async {
        if (opts.path == '/users/current.json') {
          return jsonResp({
            'user': {
              'id': 1,
              'login': 'admin',
              'firstname': 'Redmine',
              'lastname': 'Admin',
              'admin': true,
            }
          });
        }
        if (opts.path == '/projects.json') {
          return jsonResp({
            'projects': [
              {'id': 1, 'identifier': 'fwd', 'name': 'Fwd'}
            ]
          });
        }
        if (opts.path == '/trackers.json') {
          return jsonResp({'trackers': []});
        }
        if (opts.path == '/issue_statuses.json') {
          return jsonResp({'issue_statuses': []});
        }
        if (opts.path == '/enumerations/issue_priorities.json') {
          return jsonResp({'issue_priorities': []});
        }
        if (opts.path == '/custom_fields.json') {
          return jsonResp({'custom_fields': []});
        }
        return jsonResp({});
      });
    final okMeta = await RedmineApiClient(server, dioOverride: dioValid)
        .getMetadata(requireAuthenticatedUser: true);
    expect(okMeta.user?.isAuthenticated, isTrue);
    expect(okMeta.user?.login, 'admin');
    expect(okMeta.projects, hasLength(1));

    // Localized formatting covers Redmine 7.0 Integrations path and legacy API path
    const zh = AppStrings(ResolvedLanguage.zhHans);
    final msg = formatRedmineErrorMessage(
      const RedmineAuthVerificationException(
        issue: RedmineAuthVerificationIssue.anonymousFallback,
        statusCode: 403,
      ),
      zh,
    );
    expect(msg, contains('启用 REST web service'));
    expect(msg, contains('管理 → 配置 → 集成'));
  });

  test('formatStoredOutboxError maps legacy and compact HTTP errors accurately without misreporting 403 as 422', () {
    const zh = AppStrings(ResolvedLanguage.zhHans);

    const legacy403 =
        'DioException [bad response]: This exception was thrown because the response has a status code of 403 and RequestOptions.validateStatus was configured to throw for this status code.';
    expect(formatStoredOutboxError(legacy403, zh), zh.errForbidden);
    expect(formatStoredOutboxError(legacy403, zh), isNot(contains('422')));

    const legacy401 =
        'DioException [bad response]: This exception was thrown because the response has a status code of 401';
    expect(formatStoredOutboxError(legacy401, zh), zh.errUnauthorized);

    const legacy404 =
        'DioException [bad response]: This exception was thrown because the response has a status code of 404';
    expect(formatStoredOutboxError(legacy404, zh), zh.errNotFound);

    const legacy503 =
        'DioException [bad response]: This exception was thrown because the response has a status code of 503';
    expect(formatStoredOutboxError(legacy503, zh), zh.errServerStatus(503));

    const legacy422 =
        'DioException [bad response]: This exception was thrown because the response has a status code of 422';
    expect(formatStoredOutboxError(legacy422, zh), zh.legacyValidation422Summary);

    expect(formatStoredOutboxError('HTTP 403', zh), zh.errForbidden);
    expect(formatStoredOutboxError('HTTP 401', zh), zh.errUnauthorized);
    expect(formatStoredOutboxError('HTTP 422', zh), zh.legacyValidation422Summary);
    expect(formatStoredOutboxError('TIMEOUT', zh), zh.errTimeout);
    expect(formatStoredOutboxError('CONNECTION_ERROR', zh), zh.errConnection);
    expect(formatStoredOutboxError('Unit 不能为空', zh), 'Unit 不能为空');

    final dio403 = DioException(
      requestOptions: RequestOptions(path: '/uploads.json'),
      response: Response(
        requestOptions: RequestOptions(path: '/uploads.json'),
        statusCode: 403,
      ),
      type: DioExceptionType.badResponse,
    );
    expect(extractStoredOutboxError(dio403), 'HTTP 403');
  });
}
