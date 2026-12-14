import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/api/redmine_api_client.dart';
import '../data/local/app_database.dart';
import '../data/models/app_settings.dart';
import '../data/models/form_rule_models.dart';
import '../data/models/redmine_models.dart';
import '../services/local_file_store.dart';
import '../services/outbox_sync_service.dart';
import '../services/voice_input_service.dart';

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  LocalFileStore.configureBlobDatabase(db);
  return db;
});

final voiceInputServiceProvider = Provider<VoiceInputService>((ref) {
  final svc = VoiceInputService();
  ref.onDispose(svc.dispose);
  return svc;
});

final outboxSyncServiceProvider = Provider<OutboxSyncService>(
  (ref) => OutboxSyncService(db: ref.watch(appDatabaseProvider)),
);

// === App Settings ===

class AppSettingsNotifier extends StateNotifier<AppSettings> {
  AppSettingsNotifier() : super(const AppSettings()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final rawLang = prefs.getString('app_language');
    final appLanguage = AppLanguage.values.firstWhere(
      (e) => e.name == rawLang,
      orElse: () => AppLanguage.system,
    );
    final rawAsrLang = prefs.getString('asr_language');
    final asrLanguage = CloudAsrLanguage.values.firstWhere(
      (e) => e.name == rawAsrLang,
      orElse: () => CloudAsrLanguage.zhHans,
    );
    state = AppSettings(
      language: appLanguage,
      watermarkEnabled: prefs.getBool('wm_enabled') ?? false,
      watermarkShowTime: prefs.getBool('wm_time') ?? true,
      watermarkShowProject: prefs.getBool('wm_project') ?? true,
      watermarkShowUnit: prefs.getBool('wm_unit') ?? true,
      watermarkCustomText: prefs.getString('wm_custom') ?? '',
      photoMaxDimension: prefs.getInt('photo_max_dim') ?? 1600,
      photoJpegQuality: prefs.getInt('photo_quality') ?? 82,
      voiceMode: prefs.getString('voice_mode') == 'cloud'
          ? VoiceInputMode.cloud
          : VoiceInputMode.system,
      cloudAsrProvider: prefs.getString('asr_provider') == 'gemini'
          ? CloudAsrProvider.gemini
          : CloudAsrProvider.whisper,
      cloudAsrLanguage: asrLanguage,
      cloudAsrBaseUrl:
          prefs.getString('asr_base_url') ?? 'https://api.openai.com/v1',
      cloudAsrModel: prefs.getString('asr_model') ?? 'whisper-1',
      cloudAsrApiKey: prefs.getString('asr_api_key') ?? '',
    );
  }

  Future<void> update(AppSettings next) async {
    state = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_language', next.language.name);
    await prefs.setBool('wm_enabled', next.watermarkEnabled);
    await prefs.setBool('wm_time', next.watermarkShowTime);
    await prefs.setBool('wm_project', next.watermarkShowProject);
    await prefs.setBool('wm_unit', next.watermarkShowUnit);
    await prefs.setString('wm_custom', next.watermarkCustomText);
    await prefs.setInt('photo_max_dim', next.photoMaxDimension);
    await prefs.setInt('photo_quality', next.photoJpegQuality);
    await prefs.setString('voice_mode', next.voiceMode.name);
    await prefs.setString('asr_provider', next.cloudAsrProvider.name);
    await prefs.setString('asr_language', next.cloudAsrLanguage.name);
    await prefs.setString('asr_base_url', next.cloudAsrBaseUrl);
    await prefs.setString('asr_model', next.cloudAsrModel);
    await prefs.setString('asr_api_key', next.cloudAsrApiKey);
  }
}

final appSettingsProvider =
    StateNotifierProvider<AppSettingsNotifier, AppSettings>(
  (ref) => AppSettingsNotifier(),
);

// === Servers ===

class ServersNotifier extends StateNotifier<AsyncValue<List<ServerConnection>>> {
  final AppDatabase _db;

  ServersNotifier(this._db) : super(const AsyncValue.loading()) {
    reload();
  }

  Future<void> reload() async {
    try {
      final list = await _db.listServers();
      state = AsyncValue.data(list);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> upsert(ServerConnection server) async {
    await _db.upsertServer(server);
    await reload();
  }

  Future<void> setDefault(String id) async {
    await _db.setDefaultServer(id);
    await reload();
  }

  Future<void> setLastProject(String serverId, int? projectId) async {
    await _db.updateServerLastProject(serverId, projectId);
    await reload();
  }

  Future<void> delete(String id) async {
    await _db.deleteServer(id);
    await reload();
  }
}

final serversProvider =
    StateNotifierProvider<ServersNotifier, AsyncValue<List<ServerConnection>>>(
  (ref) => ServersNotifier(ref.watch(appDatabaseProvider)),
);

final activeServerProvider = Provider<ServerConnection?>((ref) {
  final servers = ref.watch(serversProvider).valueOrNull ?? const [];
  if (servers.isEmpty) return null;
  return servers.cast<ServerConnection?>().firstWhere(
        (s) => s?.isDefault == true,
        orElse: () => servers.first,
      );
});

(
    String,
    String,
    ServerAuthType,
    String,
    String,
    String,
    bool,
  )? _serverConnectionIdentity(ServerConnection? s) {
  if (s == null) return null;
  return (
    s.id,
    s.normalizedBaseUrl,
    s.authType,
    s.apiKey,
    s.username,
    s.password,
    s.allowUnsafeSsl,
  );
}

final apiClientProvider = Provider<RedmineApiClient?>((ref) {
  ref.watch(activeServerProvider.select(_serverConnectionIdentity));
  final server = ref.read(activeServerProvider);
  if (server == null) return null;
  return RedmineApiClient(server);
});

// === Metadata ===

final metadataProvider =
    FutureProvider.autoDispose<RedmineMetadata?>((ref) async {
  ref.watch(activeServerProvider.select(_serverConnectionIdentity));
  final server = ref.read(activeServerProvider);
  final db = ref.watch(appDatabaseProvider);
  if (server == null) return null;

  final client = RedmineApiClient(server);
  try {
    final fresh = (await client.getMetadata()).copyWith(serverId: server.id);
    await db.saveMetadataCache(server.id, fresh);
    return fresh;
  } catch (err) {
    final cached = await db.loadMetadataCache(server.id);
    if (cached != null) return cached.copyWith(serverId: server.id);
    rethrow;
  }
});

// === Outbox ===

class OutboxNotifier extends StateNotifier<List<OutboxDraft>> {
  final AppDatabase _db;
  final OutboxSyncService _syncService;

  OutboxNotifier(this._db, this._syncService) : super(const []) {
    reload();
  }

  Future<void> reload() async {
    state = await _db.listOutboxDrafts();
  }

  Future<void> saveDraft(OutboxDraft draft) async {
    await _db.upsertOutboxDraft(draft);
    await reload();
  }

  Future<void> deleteDraft(String id) async {
    final existing = await _db.listOutboxDrafts();
    final target = existing.cast<OutboxDraft?>().firstWhere(
          (d) => d?.id == id,
          orElse: () => null,
        );
    await _db.deleteOutboxDraft(id);
    if (target != null && target.photoPaths.isNotEmpty) {
      final stillReferenced = <String>{
        for (final d in existing)
          if (d.id != id) ...d.photoPaths,
      };
      await LocalFileStore.deleteAll(
        target.photoPaths.where((path) => !stillReferenced.contains(path)),
      );
    }
    await reload();
  }

  Future<void> syncOne(OutboxDraft draft, ServerConnection server) async {
    try {
      await _syncService.syncSingleDraft(draft, server);
    } finally {
      await reload();
    }
  }

  Future<SyncBatchSummary> syncAll({
    String? serverId,
    void Function(SyncProgress progress)? onProgress,
  }) async {
    try {
      return await _syncService.syncAllPending(
        serverId: serverId,
        onProgress: onProgress,
      );
    } finally {
      await reload();
    }
  }
}

final outboxProvider =
    StateNotifierProvider<OutboxNotifier, List<OutboxDraft>>((ref) {
  return OutboxNotifier(
    ref.watch(appDatabaseProvider),
    ref.watch(outboxSyncServiceProvider),
  );
});

// === Form Rules ===

class FormRulesNotifier extends StateNotifier<List<ProjectFormRuleSet>> {
  final AppDatabase _db;

  FormRulesNotifier(this._db) : super(const []) {
    reload();
  }

  Future<void> reload() async {
    state = await _db.listAllFormRuleSets();
  }

  Future<int> importRulesFromJson(String jsonContent) async {
    final list = ProjectFormRuleSet.parseRuleSets(jsonContent);
    if (list.isEmpty) {
      throw const FormatException('未识别到有效的表单规则配置');
    }
    await _db.saveAllFormRuleSets(list);
    await reload();
    return list.length;
  }

  Future<int> syncRulesFromUrl(String url) async {
    final dio = Dio();
    final res = await dio.get<String>(
      url.trim(),
      options: Options(responseType: ResponseType.plain),
    );
    final body = res.data ?? '';
    return importRulesFromJson(body);
  }

  Future<void> saveRuleSet(ProjectFormRuleSet ruleSet) async {
    await _db.saveFormRuleSet(ruleSet);
    await reload();
  }

  Future<void> deleteRuleSet(String ruleId) async {
    await _db.deleteFormRuleSet(ruleId);
    await reload();
  }

  Future<void> clearAll() async {
    await _db.clearAllFormRules();
    await reload();
  }
}

final formRulesProvider =
    StateNotifierProvider<FormRulesNotifier, List<ProjectFormRuleSet>>((ref) {
  return FormRulesNotifier(ref.watch(appDatabaseProvider));
});
