import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:redmine_field/data/api/redmine_api_client.dart';
import 'package:redmine_field/data/local/app_database.dart';
import 'package:redmine_field/data/models/redmine_models.dart';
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
        version: 1,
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

    // 1st attempt: upload succeeds, PUT fails -> draft kept with cached token
    final firstResult = await syncSvc.syncAllPending();
    expect(firstResult.failed, 1);
    expect(uploadCalls, 1);

    final afterFail = await appDb.listOutboxDrafts();
    expect(afterFail.length, 1);
    expect(afterFail.first.status, OutboxStatus.failed);
    expect(afterFail.first.uploadedTokens[photoFile.path], '888.savedtoken');

    // 2nd attempt: reuses cached token (uploadCalls stays 1!) and PUT succeeds -> draft deleted
    final secondResult = await syncSvc.syncAllPending();
    expect(secondResult.succeeded, 1);
    expect(secondResult.failed, 0);
    expect(uploadCalls, 1);
    expect(await appDb.listOutboxDrafts(), isEmpty);

    await sqliteDb.close();
    await tempDir.delete(recursive: true);
  });
}
