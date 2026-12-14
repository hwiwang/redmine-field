import 'dart:convert';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../models/form_rule_models.dart';
import '../models/redmine_models.dart';
import '../../utils/redmine_validation_helper.dart';

class AppDatabase {
  Database? _db;
  final Database? injectedDb;

  AppDatabase({this.injectedDb});

  Future<Database> get database async {
    if (injectedDb != null) return injectedDb!;
    if (_db != null) return _db!;

    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'redmine_field.db');
    _db = await openDatabase(
      fullPath,
      version: 3,
      onCreate: (db, version) async => createSchema(db),
      onUpgrade: (db, oldVersion, newVersion) async =>
          upgradeSchema(db, oldVersion, newVersion),
    );
    return _db!;
  }

  static Future<void> upgradeSchema(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      await _createLocalBlobsTable(db);
    }
    if (oldVersion < 3) {
      await _createFormRulesTable(db);
    }
  }

  static Future<void> _createLocalBlobsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS local_blobs (
        blob_key TEXT PRIMARY KEY,
        bytes BLOB NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createFormRulesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS form_rules (
        rule_id TEXT PRIMARY KEY,
        server_pattern TEXT NOT NULL,
        project_pattern TEXT NOT NULL,
        name TEXT NOT NULL,
        rule_json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  static Future<void> createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS servers (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        base_url TEXT NOT NULL,
        auth_type TEXT NOT NULL,
        api_key TEXT,
        username TEXT,
        password TEXT,
        allow_unsafe_ssl INTEGER NOT NULL DEFAULT 0,
        is_default INTEGER NOT NULL DEFAULT 0,
        last_project_id INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS metadata_cache (
        server_id TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS issues_cache (
        cache_key TEXT PRIMARY KEY,
        server_id TEXT NOT NULL,
        json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS field_defaults (
        scope_key TEXT PRIMARY KEY,
        json TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS outbox_drafts (
        id TEXT PRIMARY KEY,
        server_id TEXT NOT NULL,
        draft_type TEXT NOT NULL,
        issue_id INTEGER,
        project_id INTEGER NOT NULL,
        project_name TEXT,
        summary TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        photo_paths_json TEXT NOT NULL,
        target_photo_cf_id INTEGER,
        uploaded_tokens_json TEXT NOT NULL,
        status TEXT NOT NULL,
        error_message TEXT,
        retry_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await _createLocalBlobsTable(db);
  }

  // === Servers ===

  Future<List<ServerConnection>> listServers() async {
    final db = await database;
    final rows = await db.query('servers', orderBy: 'is_default DESC, name ASC');
    return rows.map(ServerConnection.fromDbMap).toList();
  }

  Future<void> upsertServer(ServerConnection server) async {
    final db = await database;
    if (server.isDefault) {
      await db.update('servers', {'is_default': 0});
    }
    await db.insert(
      'servers',
      server.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> setDefaultServer(String id) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.update('servers', {'is_default': 0});
      await txn.update('servers', {'is_default': 1}, where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> updateServerLastProject(String serverId, int? projectId) async {
    final db = await database;
    await db.update(
      'servers',
      {'last_project_id': projectId},
      where: 'id = ?',
      whereArgs: [serverId],
    );
  }

  Future<void> deleteServer(String id) async {
    final db = await database;
    await db.delete('servers', where: 'id = ?', whereArgs: [id]);
    final remaining = await listServers();
    if (remaining.isNotEmpty && !remaining.any((s) => s.isDefault)) {
      await setDefaultServer(remaining.first.id);
    }
  }

  // === Metadata Cache ===

  Future<void> saveMetadataCache(String serverId, RedmineMetadata meta) async {
    final db = await database;
    await db.insert(
      'metadata_cache',
      {
        'server_id': serverId,
        'json': jsonEncode(meta.toJson()),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<RedmineMetadata?> loadMetadataCache(String serverId) async {
    final db = await database;
    final rows = await db.query(
      'metadata_cache',
      where: 'server_id = ?',
      whereArgs: [serverId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final map = jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
      return RedmineMetadata.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  // === Issues Cache ===

  Future<void> saveIssuesCache(
    String cacheKey,
    String serverId,
    List<RedmineIssue> issues,
  ) async {
    final db = await database;
    await db.insert(
      'issues_cache',
      {
        'cache_key': cacheKey,
        'server_id': serverId,
        'json': jsonEncode(issues.map((i) => i.toJson()).toList()),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<RedmineIssue>> loadIssuesCache(String cacheKey) async {
    final db = await database;
    final rows = await db.query(
      'issues_cache',
      where: 'cache_key = ?',
      whereArgs: [cacheKey],
      limit: 1,
    );
    if (rows.isEmpty) return const [];
    try {
      final list = jsonDecode(rows.first['json'] as String) as List;
      return list
          .whereType<Map<String, dynamic>>()
          .map(RedmineIssue.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  // === Consecutive Inspection Field Defaults ===

  Future<void> saveFieldDefaults(
    String serverId,
    int projectId,
    Map<String, dynamic> defaults,
  ) async {
    final db = await database;
    await db.insert(
      'field_defaults',
      {
        'scope_key': '$serverId::$projectId',
        'json': jsonEncode(defaults),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>> loadFieldDefaults(
    String serverId,
    int projectId,
  ) async {
    final db = await database;
    final rows = await db.query(
      'field_defaults',
      where: 'scope_key = ?',
      whereArgs: ['$serverId::$projectId'],
      limit: 1,
    );
    if (rows.isEmpty) return const {};
    try {
      return jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
    } catch (_) {
      return const {};
    }
  }

  // === Learned Required Fields ===

  Future<LearnedRequiredFields> loadLearnedRequiredFields(
    String serverId,
    int projectId,
    int? trackerId,
  ) async {
    final db = await database;
    final key = 'learned_required::$serverId::$projectId::${trackerId ?? 0}';
    final rows = await db.query(
      'field_defaults',
      where: 'scope_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return const LearnedRequiredFields();
    try {
      final map = jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
      return LearnedRequiredFields.fromJson(map);
    } catch (_) {
      return const LearnedRequiredFields();
    }
  }

  Future<void> saveLearnedRequiredFields(
    String serverId,
    int projectId,
    int? trackerId,
    LearnedRequiredFields learned,
  ) async {
    final db = await database;
    final key = 'learned_required::$serverId::$projectId::${trackerId ?? 0}';
    await db.insert(
      'field_defaults',
      {
        'scope_key': key,
        'json': jsonEncode(learned.toJson()),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearAllLearnedRequiredFields() async {
    final db = await database;
    await db.delete(
      'field_defaults',
      where: 'scope_key LIKE ?',
      whereArgs: ['learned_required::%'],
    );
  }

  // === Per-Project/Tracker Form Schema Cache ===

  Future<ProjectFormSchema?> loadProjectFormSchema(
    String serverId,
    int projectId,
    int? trackerId,
  ) async {
    final db = await database;
    final key = 'form_schema::$serverId::$projectId::${trackerId ?? 0}';
    final rows = await db.query(
      'field_defaults',
      where: 'scope_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final map =
          jsonDecode(rows.first['json'] as String) as Map<String, dynamic>;
      return ProjectFormSchema.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveProjectFormSchema(
    String serverId,
    int projectId,
    int? trackerId,
    ProjectFormSchema schema,
  ) async {
    final db = await database;
    final key = 'form_schema::$serverId::$projectId::${trackerId ?? 0}';
    await db.insert(
      'field_defaults',
      {
        'scope_key': key,
        'json': jsonEncode(schema.toJson()),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // === Outbox Drafts ===

  Future<List<OutboxDraft>> listOutboxDrafts({String? serverId}) async {
    final db = await database;
    final rows = await db.query(
      'outbox_drafts',
      where: serverId != null ? 'server_id = ?' : null,
      whereArgs: serverId != null ? [serverId] : null,
      orderBy: 'created_at DESC',
    );
    return rows.map(OutboxDraft.fromDbMap).toList();
  }

  Future<void> upsertOutboxDraft(OutboxDraft draft) async {
    final db = await database;
    await db.insert(
      'outbox_drafts',
      draft.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteOutboxDraft(String id) async {
    final db = await database;
    await db.delete('outbox_drafts', where: 'id = ?', whereArgs: [id]);
  }

  // === Local Binary Blobs (Web photo/draft storage) ===

  Future<void> saveBlob(String blobKey, Uint8List bytes) async {
    final db = await database;
    await db.insert(
      'local_blobs',
      {
        'blob_key': blobKey,
        'bytes': bytes,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Uint8List?> loadBlob(String blobKey) async {
    final db = await database;
    final rows = await db.query(
      'local_blobs',
      columns: ['bytes'],
      where: 'blob_key = ?',
      whereArgs: [blobKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = rows.first['bytes'];
    if (raw is Uint8List) return raw;
    if (raw is List<int>) return Uint8List.fromList(raw);
    return null;
  }

  Future<bool> blobExists(String blobKey) async {
    final db = await database;
    final rows = await db.query(
      'local_blobs',
      columns: ['blob_key'],
      where: 'blob_key = ?',
      whereArgs: [blobKey],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> deleteBlob(String blobKey) async {
    final db = await database;
    await db.delete(
      'local_blobs',
      where: 'blob_key = ?',
      whereArgs: [blobKey],
    );
  }

  // === Dynamic Form Rules ===

  Future<void> saveFormRuleSet(ProjectFormRuleSet ruleSet) async {
    final db = await database;
    await db.insert(
      'form_rules',
      {
        'rule_id': ruleSet.id,
        'server_pattern': ruleSet.serverUrlPattern ?? '',
        'project_pattern': ruleSet.projectIdentifier ?? '',
        'name': ruleSet.name,
        'rule_json': jsonEncode(ruleSet.toJson()),
        'updated_at': ruleSet.updatedAt,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> saveAllFormRuleSets(List<ProjectFormRuleSet> ruleSets) async {
    for (final r in ruleSets) {
      await saveFormRuleSet(r);
    }
  }

  Future<List<ProjectFormRuleSet>> listAllFormRuleSets() async {
    final db = await database;
    final rows = await db.query('form_rules', orderBy: 'updated_at DESC');
    final results = <ProjectFormRuleSet>[];
    for (final row in rows) {
      try {
        final jsonStr = row['rule_json'] as String?;
        if (jsonStr != null && jsonStr.isNotEmpty) {
          final map = jsonDecode(jsonStr) as Map<String, dynamic>;
          results.add(ProjectFormRuleSet.fromJson(map));
        }
      } catch (_) {}
    }
    return results;
  }

  Future<List<ProjectFormRuleSet>> loadMatchingRuleSets({
    required String serverBaseUrl,
    String? projectIdentifier,
  }) async {
    final all = await listAllFormRuleSets();
    return all
        .where((r) => r.matchesServerAndProject(
              serverBaseUrl: serverBaseUrl,
              currentProjectIdentifier: projectIdentifier,
            ))
        .toList();
  }

  Future<void> deleteFormRuleSet(String ruleId) async {
    final db = await database;
    await db.delete('form_rules', where: 'rule_id = ?', whereArgs: [ruleId]);
  }

  Future<void> clearAllFormRules() async {
    final db = await database;
    await db.delete('form_rules');
  }
}
