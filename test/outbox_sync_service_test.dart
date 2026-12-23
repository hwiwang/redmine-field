import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:redmine_field/data/api/redmine_api_client.dart';
import 'package:redmine_field/data/local/app_database.dart';
import 'package:redmine_field/data/models/redmine_models.dart';
import 'package:redmine_field/services/local_file_store.dart';
import 'package:redmine_field/services/outbox_sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MockUploadAdapter implements HttpClientAdapter {
  final Future<ResponseBody> Function(RequestOptions options) onRequest;
  _MockUploadAdapter(this.onRequest);

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      onRequest(options);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  test('OutboxSyncService persists uploaded tokens on partial failure and completes on retry without duplicate upload', () async {
    final tempDir = await Directory.systemTemp.createTemp('outbox_test_');
    final photoFile = File(p.join(tempDir.path, 'closed_test.jpg'));
    await photoFile.writeAsBytes([10, 20, 30, 40]);

    final sqliteDb = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) => AppDatabase.createSchema(db),
      ),
    );
    final appDb = AppDatabase(injectedDb: sqliteDb);

    const server = ServerConnection(
      id: 'srv1',
      name: 'SHSSBR',
      baseUrl: 'https://example.test',
      apiKey: 'dummy',
    );
    await appDb.upsertServer(server);

    final draft = OutboxDraft(
      id: 'd1',
      serverId: 'srv1',
      type: OutboxDraftType.close,
      issueId: 888,
      projectId: 1,
      projectName: 'Punch',
      summary: '闭环 #888',
      payload: {'status_id': 3, 'notes': '已闭环'},
      photoPaths: [photoFile.path],
      targetPhotoCfId: 8,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    await appDb.upsertOutboxDraft(draft);

    var uploadCalls = 0;
    var putAttempts = 0;
    var putSucceeded = false;

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _MockUploadAdapter((opts) async {
      if (opts.path == '/uploads.json') {
        uploadCalls++;
        return ResponseBody.fromString(
          jsonEncode({
            'upload': {'token': '888.savedtoken'}
          }),
          201,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues/888.json' && opts.method == 'GET') {
        return ResponseBody.fromString(
          jsonEncode({
            'issue': {
              'id': 888,
              'project': {'id': 1, 'name': 'Punch'},
              'tracker': {'id': 1, 'name': 'FWD Punch'},
              'status': {'id': putSucceeded ? 3 : 1, 'name': putSucceeded ? 'Completed' : 'New'},
              'priority': {'id': 3, 'name': 'C'},
              'author': {'id': 1, 'name': 'Tester'},
              'subject': '闭环 #888',
              'custom_fields': [
                {'id': 8, 'name': 'Closed picture', 'value': putSucceeded ? '9001' : ''},
              ],
              'attachments': [],
            }
          }),
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues/888.json' && opts.method == 'PUT') {
        putAttempts++;
        if (putAttempts == 1) {
          return ResponseBody.fromString('Temporary error', 503);
        }
        putSucceeded = true;
        return ResponseBody.fromString('', 204);
      }
      return ResponseBody.fromString('{}', 404);
    });

    final syncSvc = OutboxSyncService(
      db: appDb,
      clientFactory: (s) => RedmineApiClient(s, dioOverride: dio),
    );

    // 1st attempt: upload succeeds, PUT fails -> draft & local photo kept with cached token
    final firstResult = await syncSvc.syncAllPending();
    expect(firstResult.failed, 1);
    expect(uploadCalls, 1);
    expect(await photoFile.exists(), isTrue);

    final afterFail = await appDb.listOutboxDrafts();
    expect(afterFail.length, 1);
    expect(afterFail.first.status, OutboxStatus.failed);
    expect(afterFail.first.uploadedTokens[photoFile.path], '888.savedtoken');

    // 2nd attempt: reuses cached token (uploadCalls stays 1!) and PUT succeeds -> draft & photo deleted
    final secondResult = await syncSvc.syncAllPending();
    expect(secondResult.succeeded, 1);
    expect(secondResult.failed, 0);
    expect(uploadCalls, 1);
    expect(await appDb.listOutboxDrafts(), isEmpty);
    expect(await photoFile.exists(), isFalse);

    await sqliteDb.close();
    await tempDir.delete(recursive: true);
  });

  test('AppDatabase v1 -> v2 upgrade adds local_blobs and LocalFileStore manages web_blob lifecycle', () async {
    final sqliteDb = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE servers (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              base_url TEXT NOT NULL,
              auth_type TEXT NOT NULL
            )
          ''');
        },
      ),
    );

    await AppDatabase.upgradeSchema(sqliteDb, 1, 2);
    final appDb = AppDatabase(injectedDb: sqliteDb);
    LocalFileStore.configureBlobDatabase(appDb);

    final payload = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 42, 99]);
    final blobPath = await LocalFileStore.saveVirtualBlob(
      payload,
      prefix: 'field',
      extension: '.jpg',
    );
    expect(LocalFileStore.isVirtualWebPath(blobPath), isTrue);
    expect(await LocalFileStore.exists(blobPath), isTrue);
    expect(await LocalFileStore.readBytes(blobPath), payload);

    await LocalFileStore.delete(blobPath);
    expect(await LocalFileStore.exists(blobPath), isFalse);
    expect(await appDb.loadBlob(blobPath), isNull);

    await sqliteDb.close();
  });

  test('OutboxSyncService keeps shared local photo until last referencing draft completes', () async {
    final tempDir = await Directory.systemTemp.createTemp('outbox_shared_');
    final sharedPhoto = File(p.join(tempDir.path, 'shared.jpg'));
    await sharedPhoto.writeAsBytes([1, 2, 3, 4]);

    final sqliteDb = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) => AppDatabase.createSchema(db),
      ),
    );
    final appDb = AppDatabase(injectedDb: sqliteDb);

    const server = ServerConnection(
      id: 'srv1',
      name: 'Test',
      baseUrl: 'https://example.test',
      apiKey: 'dummy',
    );
    await appDb.upsertServer(server);

    final now = DateTime.now();
    final draft1 = OutboxDraft(
      id: 'd1',
      serverId: 'srv1',
      type: OutboxDraftType.create,
      projectId: 1,
      summary: 'Draft 1',
      payload: {'project_id': 1, 'subject': 'Draft 1'},
      photoPaths: [sharedPhoto.path],
      createdAt: now,
      updatedAt: now,
    );
    final draft2 = OutboxDraft(
      id: 'd2',
      serverId: 'srv1',
      type: OutboxDraftType.create,
      projectId: 1,
      summary: 'Draft 2',
      payload: {'project_id': 1, 'subject': 'Draft 2'},
      photoPaths: [sharedPhoto.path],
      createdAt: now.add(const Duration(seconds: 1)),
      updatedAt: now.add(const Duration(seconds: 1)),
    );
    await appDb.upsertOutboxDraft(draft1);
    await appDb.upsertOutboxDraft(draft2);

    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'));
    dio.httpClientAdapter = _MockUploadAdapter((opts) async {
      if (opts.path == '/uploads.json') {
        return ResponseBody.fromString(
          jsonEncode({
            'upload': {'token': '101.tok'}
          }),
          201,
          headers: {
            Headers.contentTypeHeader: ['application/json']
          },
        );
      }
      if (opts.path == '/issues.json' && opts.method == 'POST') {
        return ResponseBody.fromString(
          jsonEncode({
            'issue': {
              'id': 500,
              'project': {'id': 1, 'name': 'P'},
              'tracker': {'id': 1, 'name': 'T'},
              'status': {'id': 1, 'name': 'New'},
              'priority': {'id': 1, 'name': 'C'},
              'author': {'id': 1, 'name': 'Tester'},
              'subject': 'Created',
              'attachments': [
                {'id': 77, 'filename': 'shared.jpg', 'content_type': 'image/jpeg'},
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

    final syncSvc = OutboxSyncService(
      db: appDb,
      clientFactory: (s) => RedmineApiClient(s, dioOverride: dio),
    );

    await syncSvc.syncSingleDraft(draft1, server);
    expect(await sharedPhoto.exists(), isTrue);

    await syncSvc.syncSingleDraft(draft2, server);
    expect(await sharedPhoto.exists(), isFalse);

    await sqliteDb.close();
    await tempDir.delete(recursive: true);
  });

  test('OutboxSyncService stores compact HTTP 403 marker instead of raw DioException dump on upload 403', () async {
    final tempDir = await Directory.systemTemp.createTemp('outbox_403_');
    final photoFile = File(p.join(tempDir.path, 'site_403.jpg'));
    await photoFile.writeAsBytes([1, 2, 3, 4]);

    final sqliteDb = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) => AppDatabase.createSchema(db),
      ),
    );
    final appDb = AppDatabase(injectedDb: sqliteDb);

    const server = ServerConnection(
      id: 'srv403',
      name: 'Redmine 7',
      baseUrl: 'https://redmine7.test',
      authType: ServerAuthType.basic,
      username: 'admin',
      password: 'secret',
    );
    await appDb.upsertServer(server);

    final now = DateTime.now();
    final draft = OutboxDraft(
      id: 'd403',
      serverId: 'srv403',
      type: OutboxDraftType.create,
      projectId: 1,
      projectName: 'Fwd',
      summary: '错了不是那个',
      payload: {'project_id': 1, 'subject': '错了不是那个'},
      photoPaths: [photoFile.path],
      createdAt: now,
      updatedAt: now,
    );
    await appDb.upsertOutboxDraft(draft);

    final dio = Dio(BaseOptions(baseUrl: server.baseUrl))
      ..httpClientAdapter = _MockUploadAdapter((opts) async {
        return ResponseBody.fromString('Forbidden', 403);
      });

    final syncSvc = OutboxSyncService(
      db: appDb,
      clientFactory: (s) => RedmineApiClient(s, dioOverride: dio),
    );

    await expectLater(
      syncSvc.syncSingleDraft(draft, server),
      throwsA(isA<DioException>()),
    );

    final stored = await appDb.listOutboxDrafts();
    expect(stored, hasLength(1));
    expect(stored.first.status, OutboxStatus.failed);
    expect(stored.first.errorMessage, 'HTTP 403');

    await sqliteDb.close();
    await tempDir.delete(recursive: true);
  });
}
