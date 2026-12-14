import 'package:path/path.dart' as p;
import '../data/api/redmine_api_client.dart';
import '../data/local/app_database.dart';
import '../data/models/redmine_models.dart';
import '../utils/redmine_validation_helper.dart';
import 'local_file_store.dart';

class SyncProgress {
  final int current;
  final int total;
  final String message;

  const SyncProgress({
    required this.current,
    required this.total,
    required this.message,
  });
}

class SyncBatchSummary {
  final int succeeded;
  final int failed;
  final List<String> errors;

  const SyncBatchSummary({
    required this.succeeded,
    required this.failed,
    this.errors = const [],
  });
}

class OutboxSyncService {
  final AppDatabase db;
  final RedmineApiClient Function(ServerConnection server) clientFactory;

  OutboxSyncService({
    required this.db,
    RedmineApiClient Function(ServerConnection server)? clientFactory,
  }) : clientFactory = clientFactory ?? ((s) => RedmineApiClient(s));

  Future<void> syncSingleDraft(OutboxDraft draft, ServerConnection server) async {
    var working = draft.copyWith(
      status: OutboxStatus.syncing,
      clearError: true,
      updatedAt: DateTime.now(),
    );
    await db.upsertOutboxDraft(working);

    try {
      final client = clientFactory(server);
      final tokensByPath = Map<String, String>.from(working.uploadedTokens);
      final orderedTokens = <UploadedFileToken>[];

      for (final localPath in working.photoPaths) {
        final filename = p.basename(localPath);
        final cachedToken = tokensByPath[localPath];
        if (cachedToken != null && cachedToken.isNotEmpty) {
          orderedTokens
              .add(UploadedFileToken(token: cachedToken, filename: filename));
          continue;
        }
        if (!await LocalFileStore.exists(localPath)) {
          throw Exception('本地照片已不存在: $filename');
        }
        final uploaded = await client.uploadFile(localPath, filename);
        tokensByPath[localPath] = uploaded.token;
        orderedTokens.add(uploaded);

        // Persist each uploaded token immediately so retries never re-upload succeeded photos
        working = working.copyWith(
          uploadedTokens: Map<String, String>.from(tokensByPath),
          updatedAt: DateTime.now(),
        );
        await db.upsertOutboxDraft(working);
      }

      if (working.type == OutboxDraftType.create) {
        await client.createIssue(
          fields: working.payload,
          uploadedPhotos: orderedTokens,
          asFoundCfId: working.targetPhotoCfId,
        );
      } else {
        final issueId = working.issueId;
        if (issueId == null || issueId <= 0) {
          throw Exception('闭环草稿缺少 issueId');
        }
        await client.updateIssue(
          issueId: issueId,
          fields: working.payload,
          uploadedPhotos: orderedTokens,
          closedCfId: working.targetPhotoCfId,
        );
      }

      await db.deleteOutboxDraft(working.id);
      if (working.photoPaths.isNotEmpty) {
        final remaining = await db.listOutboxDrafts();
        final stillReferenced = <String>{
          for (final d in remaining) ...d.photoPaths,
        };
        await LocalFileStore.deleteAll(
          working.photoPaths.where((path) => !stillReferenced.contains(path)),
        );
      }
    } catch (err) {
      final valErr = tryExtractRedmineValidationError(err);
      final cleanMsg = valErr != null ? valErr.formattedMessage : err.toString();
      await db.upsertOutboxDraft(
        working.copyWith(
          status: OutboxStatus.failed,
          errorMessage: cleanMsg,
          retryCount: working.retryCount + 1,
          updatedAt: DateTime.now(),
        ),
      );
      rethrow;
    }
  }

  Future<SyncBatchSummary> syncAllPending({
    String? serverId,
    void Function(SyncProgress progress)? onProgress,
  }) async {
    final servers = await db.listServers();
    final serverById = {for (final s in servers) s.id: s};
    final drafts = await db.listOutboxDrafts(serverId: serverId);
    if (drafts.isEmpty) {
      return const SyncBatchSummary(succeeded: 0, failed: 0);
    }

    var succeeded = 0;
    var failed = 0;
    final errors = <String>[];

    for (var i = 0; i < drafts.length; i++) {
      final draft = drafts[i];
      onProgress?.call(
        SyncProgress(
          current: i + 1,
          total: drafts.length,
          message: '正在同步 (${i + 1}/${drafts.length}): ${draft.summary}',
        ),
      );
      final server = serverById[draft.serverId];
      if (server == null) {
        failed++;
        errors.add('${draft.summary}: 未找到对应服务器配置');
        continue;
      }
      try {
        await syncSingleDraft(draft, server);
        succeeded++;
      } catch (e) {
        failed++;
        errors.add('${draft.summary}: $e');
      }
    }

    return SyncBatchSummary(
      succeeded: succeeded,
      failed: failed,
      errors: errors,
    );
  }
}
