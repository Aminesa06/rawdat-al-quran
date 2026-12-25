import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import '../sync/domain/sync_queue_operation.dart';

/// قاعدة البيانات المحلية SQLite للعمل دون اتصال، مع بنية طابور المزامنة (Sync Queue).
/// في المرحلة الأولى يتم تجهيز المخطط والترحيل الآمن دون تشغيل محرك المزامنة الكامل.
class LocalDatabase {
  LocalDatabase._({
    DatabaseFactory? databaseFactory,
    String? databasePath,
  })  : _databaseFactory = databaseFactory ?? sqflite.databaseFactory,
        _databasePath = databasePath;

  static final LocalDatabase instance = LocalDatabase._();

  factory LocalDatabase.testing({
    required DatabaseFactory databaseFactory,
    required String databasePath,
  }) {
    return LocalDatabase._(
      databaseFactory: databaseFactory,
      databasePath: databasePath,
    );
  }

  static const String dbName = 'rawdat_al_quran.db';
  static const int schemaVersion = 7;

  Database? _db;
  Future<Database>? _databaseFuture;
  Future<void>? _closeFuture;
  final DatabaseFactory _databaseFactory;
  final String? _databasePath;

  Future<Database> get database async {
    while (true) {
      final closing = _closeFuture;
      if (closing == null) break;
      await closing;
    }

    if (_db != null) return _db!;

    final opening = _databaseFuture;
    if (opening != null) return opening;

    final future = _openDatabase().then((db) {
      _db = db;
      return db;
    });
    _databaseFuture = future;
    try {
      return await future;
    } finally {
      if (identical(_databaseFuture, future)) _databaseFuture = null;
    }
  }

  Future<void> close() {
    final existingClose = _closeFuture;
    if (existingClose != null) return existingClose;

    late final Future<void> future;
    future = _closeDatabase().whenComplete(() {
      if (identical(_closeFuture, future)) _closeFuture = null;
    });
    _closeFuture = future;
    return future;
  }

  Future<Database> _openDatabase() async {
    final fullPath = _databasePath ?? p.join(await getDatabasesPath(), dbName);
    return _databaseFactory.openDatabase(
      fullPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  Future<void> _closeDatabase() async {
    final opening = _databaseFuture;
    if (opening != null) {
      try {
        await opening;
      } catch (_) {
        return;
      }
    }

    final db = _db;
    if (db == null) return;
    if (db.isOpen) await db.close();
    _db = null;
  }

  Future<void> _onCreate(Database db, int version) async {
    for (final statement in initialSchemaStatements) {
      await db.execute(statement);
    }
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      for (final statement in upgradeV1ToV2Statements) {
        await db.execute(statement);
      }
    }
    if (oldVersion < 3) {
      await db.execute(_createLocalWeeklySchedulesTableStatement);
      final localSessions = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        ['local_sessions'],
      );
      if (localSessions.isNotEmpty) {
        final columns = await db.rawQuery('PRAGMA table_info(local_sessions)');
        if (!columns.any((column) => column['name'] == 'weekly_schedule_id')) {
          await db.execute(
            'ALTER TABLE local_sessions ADD COLUMN weekly_schedule_id TEXT',
          );
        }
      }
    }

    if (oldVersion < 4) {
      for (final statement in upgradeV3ToV4Statements) {
        await db.execute(statement);
      }
    }
    if (oldVersion < 5) {
      for (final statement in upgradeV4ToV5Statements) {
        await db.execute(statement);
      }
    }
    if (oldVersion < 6) {
      await _migrateOperationalCacheToOwnerScope(db);
    }
    if (oldVersion < 7) {
      await db.transaction((txn) async {
        await txn.execute('DROP INDEX IF EXISTS idx_local_students_group');
        await txn
            .execute('ALTER TABLE local_students RENAME TO local_students_v6');
        await txn.execute('''
          CREATE TABLE local_students (
            owner_user_id TEXT NOT NULL, id TEXT NOT NULL,
            student_code TEXT NOT NULL, first_name TEXT NOT NULL,
            last_name TEXT NOT NULL, birth_date TEXT NOT NULL,
            guardian_name TEXT NOT NULL, guardian_phone TEXT,
            group_id TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 1,
            updated_at TEXT NOT NULL, PRIMARY KEY (owner_user_id, id),
            UNIQUE(owner_user_id, student_code)
          )
        ''');
        await txn.execute('''
          INSERT INTO local_students(
            owner_user_id, id, student_code, first_name, last_name,
            birth_date, guardian_name, guardian_phone, group_id,
            is_active, updated_at
          )
          SELECT owner_user_id, id, student_code, first_name, last_name,
            birth_date, guardian_name, guardian_phone, group_id,
            is_active, updated_at
          FROM local_students_v6
        ''');
        await txn.execute('DROP TABLE local_students_v6');
        await txn.execute(
          'CREATE INDEX idx_local_students_group '
          'ON local_students(owner_user_id, group_id, is_active)',
        );
      });
    }
  }

  /// أوامر الترقية الآمنة من الإصدار 1 إلى 2 دون حذف أو تعديل الجداول الموجودة.
  static const List<String> upgradeV1ToV2Statements = [
    '''
    CREATE TABLE IF NOT EXISTS local_group_instructors (
      owner_user_id TEXT NOT NULL,
      group_id TEXT NOT NULL,
      instructor_id TEXT NOT NULL,
      role_type TEXT NOT NULL DEFAULT 'primary',
      assigned_at TEXT NOT NULL,
      PRIMARY KEY (owner_user_id, group_id, instructor_id)
    )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_local_group_instructors_instructor ON local_group_instructors(owner_user_id, instructor_id)',
  ];

  static const String _createLocalWeeklySchedulesTableStatement = '''
    CREATE TABLE IF NOT EXISTS local_weekly_schedules (
      owner_user_id TEXT NOT NULL,
      id TEXT NOT NULL,
      group_id TEXT NOT NULL,
      week_start_date TEXT NOT NULL,
      copied_from_week_id TEXT,
      created_by TEXT NOT NULL,
      created_at TEXT NOT NULL,
      PRIMARY KEY (owner_user_id, id),
      UNIQUE(owner_user_id, group_id, week_start_date)
    )
    ''';

  /// أوامر الترقية الآمنة من الإصدار 2 إلى 3 دون حذف أو إعادة إنشاء الجداول الموجودة.
  static const List<String> upgradeV2ToV3Statements = [
    _createLocalWeeklySchedulesTableStatement,
    'ALTER TABLE local_sessions ADD COLUMN weekly_schedule_id TEXT',
  ];

  static const List<String> upgradeV3ToV4Statements = [
    'ALTER TABLE sync_queue ADD COLUMN session_user_id TEXT',
    'ALTER TABLE sync_queue ADD COLUMN started_at TEXT',
    'ALTER TABLE sync_queue ADD COLUMN next_retry_at TEXT',
    'ALTER TABLE sync_queue ADD COLUMN last_attempt_at TEXT',
    'ALTER TABLE sync_queue ADD COLUMN completed_at TEXT',
    'ALTER TABLE sync_queue ADD COLUMN failure_code TEXT',
    'ALTER TABLE sync_queue ADD COLUMN payload_version INTEGER NOT NULL DEFAULT 1',
    'CREATE INDEX IF NOT EXISTS idx_sync_queue_ready ON sync_queue(status, next_retry_at, created_at)',
  ];

  static const List<String> upgradeV4ToV5Statements = [
    '''CREATE TABLE IF NOT EXISTS cache_quarantine (
      quarantine_id TEXT PRIMARY KEY,
      source_table TEXT NOT NULL,
      source_primary_key TEXT NOT NULL,
      original_row TEXT NOT NULL,
      reason TEXT NOT NULL,
      detected_at TEXT NOT NULL,
      candidate_owner_id TEXT,
      restoration_status TEXT NOT NULL DEFAULT 'quarantined',
      restored_at TEXT
    )''',
    'CREATE INDEX IF NOT EXISTS idx_cache_quarantine_source ON cache_quarantine(source_table, source_primary_key)',
    'CREATE INDEX IF NOT EXISTS idx_cache_quarantine_status ON cache_quarantine(restoration_status)',
  ];

  Future<void> _migrateOperationalCacheToOwnerScope(Database db) async {
    for (final table in _operationalTableNames) {
      final tableExists = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        [table],
      );
      if (tableExists.isEmpty) {
        final createStatement = _ownerScopedCreateStatements[table];
        if (createStatement == null) {
          throw StateError('Missing owner-scoped schema for $table');
        }
        await db.execute(createStatement);
        continue;
      }

      final existingColumns = await db.rawQuery('PRAGMA table_info($table)');
      if (existingColumns.any((column) => column['name'] == 'owner_user_id')) {
        continue;
      }
      final rows = await db.query(table);
      for (final row in rows) {
        final key = _legacyPrimaryKey(table, row);
        final originalRow = jsonEncode(row);
        await db.insert(
            'cache_quarantine',
            {
              'quarantine_id': '$table:$key',
              'source_table': table,
              'source_primary_key': key,
              'original_row': originalRow,
              'reason': 'legacy operational cache has no trusted owner_user_id',
              'detected_at': DateTime.now().toUtc().toIso8601String(),
              'candidate_owner_id': null,
              'restoration_status': 'quarantined',
              'restored_at': null,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore);
        final preserved = await db.rawQuery(
          'SELECT original_row FROM cache_quarantine WHERE quarantine_id = ?',
          ['$table:$key'],
        );
        if (preserved.isEmpty ||
            preserved.first['original_row'] != originalRow) {
          throw StateError('Failed to preserve legacy row $table:$key');
        }
      }

      await db.execute('DROP TABLE $table');
      await db.execute(_ownerScopedCreateStatements[table]!);
    }
    for (final statement in _ownerScopedIndexes) {
      await db.execute(statement);
    }

    await _verifyOwnerScopedSchema(db);
  }

  Future<void> _verifyOwnerScopedSchema(Database db) async {
    final quarantine = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
      ['cache_quarantine'],
    );
    if (quarantine.isEmpty) {
      throw StateError('cache_quarantine is missing after migration');
    }

    for (final table in _operationalTableNames) {
      final tableRows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
        [table],
      );
      if (tableRows.isEmpty) {
        throw StateError('$table is missing after migration');
      }

      final columns = await db.rawQuery('PRAGMA table_info($table)');
      final hasOwner = columns.any(
        (column) => column['name'] == 'owner_user_id',
      );
      if (!hasOwner) {
        throw StateError('$table has no owner_user_id after migration');
      }
      final invalidOwners = await db.rawQuery(
        'SELECT 1 FROM $table WHERE owner_user_id IS NULL OR trim(owner_user_id) = ? LIMIT 1',
        [''],
      );
      if (invalidOwners.isNotEmpty) {
        throw StateError('$table contains an invalid owner_user_id');
      }

      final expectedPrimaryKey = _ownerScopedPrimaryKeys[table];
      if (expectedPrimaryKey != null) {
        final primaryKeyColumns = columns
            .where((column) =>
                (column['pk'] as int?) != null && (column['pk'] as int) > 0)
            .toList()
          ..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));
        final actualPrimaryKey = primaryKeyColumns
            .map((column) => column['name'] as String)
            .toList(growable: false);
        if (!_sameColumns(actualPrimaryKey, expectedPrimaryKey)) {
          throw StateError('$table has an unexpected primary key');
        }
      }

      final expectedUnique = _ownerScopedUniqueKeys[table];
      if (expectedUnique != null) {
        final indexes = await db.rawQuery('PRAGMA index_list($table)');
        var found = false;
        for (final index in indexes) {
          if ((index['unique'] as int?) != 1) continue;
          final indexName = index['name'] as String;
          final indexColumns =
              await db.rawQuery('PRAGMA index_info($indexName)');
          final actual = indexColumns
              .map((column) => column['name'] as String)
              .toList(growable: false);
          if (_sameColumns(actual, expectedUnique)) {
            found = true;
            break;
          }
        }
        if (!found) {
          throw StateError('$table is missing its owner-scoped unique key');
        }
      }
    }

    for (final indexName in _requiredOwnerScopedIndexes) {
      final rows = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'index' AND name = ?",
        [indexName],
      );
      if (rows.isEmpty)
        throw StateError('$indexName is missing after migration');
    }
  }

  static bool _sameColumns(List<String> actual, List<String> expected) {
    if (actual.length != expected.length) return false;
    for (var index = 0; index < actual.length; index++) {
      if (actual[index] != expected[index]) return false;
    }
    return true;
  }

  static const Map<String, List<String>> _ownerScopedPrimaryKeys = {
    'local_groups': ['owner_user_id', 'id'],
    'local_group_instructors': ['owner_user_id', 'group_id', 'instructor_id'],
    'local_students': ['owner_user_id', 'id'],
    'local_weekly_schedules': ['owner_user_id', 'id'],
    'local_sessions': ['owner_user_id', 'id'],
    'local_attendance': ['owner_user_id', 'id'],
    'local_memorization': ['owner_user_id', 'id'],
    'local_ratings': ['owner_user_id', 'id'],
  };

  static const Map<String, List<String>> _ownerScopedUniqueKeys = {
    'local_group_instructors': ['owner_user_id', 'group_id', 'instructor_id'],
    'local_students': ['owner_user_id', 'student_code'],
    'local_weekly_schedules': ['owner_user_id', 'group_id', 'week_start_date'],
    'local_attendance': ['owner_user_id', 'session_id', 'student_id'],
    'local_ratings': ['owner_user_id', 'session_id', 'student_id'],
  };

  static const List<String> _requiredOwnerScopedIndexes = [
    'idx_local_students_group',
    'idx_local_group_instructors_instructor',
  ];

  static String _legacyPrimaryKey(String table, Map<String, Object?> row) {
    if (row['id'] != null) return row['id'].toString();
    if (table == 'local_group_instructors') {
      return '${row['group_id']}:${row['instructor_id']}';
    }
    return row.entries.map((entry) => '${entry.key}=${entry.value}').join('|');
  }

  static const List<String> _operationalTableNames = [
    'local_groups',
    'local_group_instructors',
    'local_students',
    'local_weekly_schedules',
    'local_sessions',
    'local_attendance',
    'local_memorization',
    'local_ratings',
  ];

  static const Map<String, String> _ownerScopedCreateStatements = {
    'local_groups': '''CREATE TABLE local_groups (
      owner_user_id TEXT NOT NULL, id TEXT NOT NULL, name TEXT NOT NULL,
      gender TEXT NOT NULL, secondary_supervisor_id TEXT,
      updated_at TEXT NOT NULL, PRIMARY KEY (owner_user_id, id)
    )''',
    'local_group_instructors': '''CREATE TABLE local_group_instructors (
      owner_user_id TEXT NOT NULL, group_id TEXT NOT NULL,
      instructor_id TEXT NOT NULL, role_type TEXT NOT NULL DEFAULT 'primary',
      assigned_at TEXT NOT NULL,
      PRIMARY KEY (owner_user_id, group_id, instructor_id)
    )''',
    'local_students': '''CREATE TABLE local_students (
      owner_user_id TEXT NOT NULL, id TEXT NOT NULL,
      student_code TEXT NOT NULL, first_name TEXT NOT NULL,
      last_name TEXT NOT NULL, birth_date TEXT NOT NULL,
      guardian_name TEXT NOT NULL, guardian_phone TEXT,
      group_id TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 1,
      updated_at TEXT NOT NULL, PRIMARY KEY (owner_user_id, id),
      UNIQUE(owner_user_id, student_code)
    )''',
    'local_weekly_schedules': '''CREATE TABLE local_weekly_schedules (
      owner_user_id TEXT NOT NULL, id TEXT NOT NULL, group_id TEXT NOT NULL,
      week_start_date TEXT NOT NULL, copied_from_week_id TEXT,
      created_by TEXT NOT NULL, created_at TEXT NOT NULL,
      PRIMARY KEY (owner_user_id, id),
      UNIQUE(owner_user_id, group_id, week_start_date)
    )''',
    'local_sessions': '''CREATE TABLE local_sessions (
      owner_user_id TEXT NOT NULL, id TEXT NOT NULL,
      weekly_schedule_id TEXT, group_id TEXT NOT NULL,
      session_type TEXT NOT NULL, allowed_ops TEXT NOT NULL,
      session_date TEXT NOT NULL, start_time TEXT NOT NULL,
      end_time TEXT NOT NULL, is_exceptional INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT NOT NULL, PRIMARY KEY (owner_user_id, id)
    )''',
    'local_attendance': '''CREATE TABLE local_attendance (
      owner_user_id TEXT NOT NULL, id TEXT NOT NULL,
      session_id TEXT NOT NULL, student_id TEXT NOT NULL,
      status TEXT NOT NULL, source TEXT NOT NULL DEFAULT 'manual',
      absence_note TEXT, recorded_by TEXT NOT NULL,
      recorded_at_device TEXT NOT NULL, sync_status TEXT NOT NULL DEFAULT 'pending',
      PRIMARY KEY (owner_user_id, id),
      UNIQUE(owner_user_id, session_id, student_id)
    )''',
    'local_memorization': '''CREATE TABLE local_memorization (
      owner_user_id TEXT NOT NULL, id TEXT NOT NULL,
      session_id TEXT NOT NULL, student_id TEXT NOT NULL,
      surah_number INTEGER NOT NULL, ayah_from INTEGER NOT NULL,
      ayah_to INTEGER NOT NULL, page_number INTEGER NOT NULL,
      recorded_by TEXT NOT NULL, recorded_at_device TEXT NOT NULL,
      sync_status TEXT NOT NULL DEFAULT 'pending',
      PRIMARY KEY (owner_user_id, id)
    )''',
    'local_ratings': '''CREATE TABLE local_ratings (
      owner_user_id TEXT NOT NULL, id TEXT NOT NULL,
      session_id TEXT NOT NULL, student_id TEXT NOT NULL,
      stars INTEGER NOT NULL, comment TEXT, rated_by TEXT NOT NULL,
      recorded_at_device TEXT NOT NULL, sync_status TEXT NOT NULL DEFAULT 'pending',
      PRIMARY KEY (owner_user_id, id),
      UNIQUE(owner_user_id, session_id, student_id)
    )''',
  };

  static const List<String> _ownerScopedIndexes = [
    'CREATE INDEX idx_local_students_group ON local_students(owner_user_id, group_id, is_active)',
    'CREATE INDEX idx_local_group_instructors_instructor ON local_group_instructors(owner_user_id, instructor_id)',
  ];

  /// أوامر إنشاء الجداول المحلية وطابور المزامنة (قابلة للاختبار المباشر).
  static const List<String> initialSchemaStatements = [
    '''
    CREATE TABLE IF NOT EXISTS local_profile (
      id TEXT PRIMARY KEY,
      username TEXT NOT NULL,
      full_name TEXT NOT NULL,
      role TEXT NOT NULL,
      is_active INTEGER NOT NULL DEFAULT 1,
      session_version INTEGER NOT NULL DEFAULT 1,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_groups (
      owner_user_id TEXT NOT NULL,
      id TEXT NOT NULL,
      name TEXT NOT NULL,
      gender TEXT NOT NULL,
      secondary_supervisor_id TEXT,
      updated_at TEXT NOT NULL,
      PRIMARY KEY (owner_user_id, id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_students (
      owner_user_id TEXT NOT NULL,
      id TEXT NOT NULL,
      student_code TEXT NOT NULL,
      first_name TEXT NOT NULL,
      last_name TEXT NOT NULL,
      birth_date TEXT NOT NULL,
      guardian_name TEXT NOT NULL,
      guardian_phone TEXT,
      group_id TEXT NOT NULL,
      is_active INTEGER NOT NULL DEFAULT 1,
      updated_at TEXT NOT NULL,
      PRIMARY KEY (owner_user_id, id),
      UNIQUE(owner_user_id, student_code)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_sessions (
      owner_user_id TEXT NOT NULL,
      id TEXT NOT NULL,
      weekly_schedule_id TEXT,
      group_id TEXT NOT NULL,
      session_type TEXT NOT NULL,
      allowed_ops TEXT NOT NULL,
      session_date TEXT NOT NULL,
      start_time TEXT NOT NULL,
      end_time TEXT NOT NULL,
      is_exceptional INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT NOT NULL,
      PRIMARY KEY (owner_user_id, id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_attendance (
      owner_user_id TEXT NOT NULL,
      id TEXT NOT NULL,
      session_id TEXT NOT NULL,
      student_id TEXT NOT NULL,
      status TEXT NOT NULL,
      source TEXT NOT NULL DEFAULT 'manual',
      absence_note TEXT,
      recorded_by TEXT NOT NULL,
      recorded_at_device TEXT NOT NULL,
      sync_status TEXT NOT NULL DEFAULT 'pending',
      PRIMARY KEY (owner_user_id, id),
      UNIQUE(owner_user_id, session_id, student_id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_memorization (
      owner_user_id TEXT NOT NULL,
      id TEXT NOT NULL,
      session_id TEXT NOT NULL,
      student_id TEXT NOT NULL,
      surah_number INTEGER NOT NULL,
      ayah_from INTEGER NOT NULL,
      ayah_to INTEGER NOT NULL,
      page_number INTEGER NOT NULL,
      recorded_by TEXT NOT NULL,
      recorded_at_device TEXT NOT NULL,
      sync_status TEXT NOT NULL DEFAULT 'pending',
      PRIMARY KEY (owner_user_id, id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_ratings (
      owner_user_id TEXT NOT NULL,
      id TEXT NOT NULL,
      session_id TEXT NOT NULL,
      student_id TEXT NOT NULL,
      stars INTEGER NOT NULL,
      comment TEXT,
      rated_by TEXT NOT NULL,
      recorded_at_device TEXT NOT NULL,
      sync_status TEXT NOT NULL DEFAULT 'pending',
      PRIMARY KEY (owner_user_id, id),
      UNIQUE(owner_user_id, session_id, student_id)
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS local_app_settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL,
      updated_at TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS cache_quarantine (
      quarantine_id TEXT PRIMARY KEY,
      source_table TEXT NOT NULL,
      source_primary_key TEXT NOT NULL,
      original_row TEXT NOT NULL,
      reason TEXT NOT NULL,
      detected_at TEXT NOT NULL,
      candidate_owner_id TEXT,
      restoration_status TEXT NOT NULL DEFAULT 'quarantined',
      restored_at TEXT
    )
    ''',
    '''
    CREATE TABLE IF NOT EXISTS sync_queue (
      operation_id TEXT PRIMARY KEY,
      entity_type TEXT NOT NULL,
      entity_id TEXT NOT NULL,
      operation_type TEXT NOT NULL,
      payload TEXT NOT NULL,
      recorded_at_device TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'pending',
      retry_count INTEGER NOT NULL DEFAULT 0,
      last_error TEXT,
      created_at TEXT NOT NULL,
      session_user_id TEXT,
      started_at TEXT,
      next_retry_at TEXT,
      last_attempt_at TEXT,
      completed_at TEXT,
      failure_code TEXT,
      payload_version INTEGER NOT NULL DEFAULT 1
    )
    ''',
    'CREATE INDEX IF NOT EXISTS idx_sync_queue_status ON sync_queue(status, created_at)',
    'CREATE INDEX IF NOT EXISTS idx_local_students_group ON local_students(owner_user_id, group_id, is_active)',
    'CREATE INDEX IF NOT EXISTS idx_cache_quarantine_source ON cache_quarantine(source_table, source_primary_key)',
    'CREATE INDEX IF NOT EXISTS idx_cache_quarantine_status ON cache_quarantine(restoration_status)',
    ...upgradeV1ToV2Statements,
    _createLocalWeeklySchedulesTableStatement,
  ];

  Future<List<SyncQueueOperation>> readSyncQueue({
    Iterable<String> statuses = const ['pending'],
    required String sessionUserId,
  }) async {
    if (sessionUserId.trim().isEmpty) return const [];
    final requestedStatuses = statuses.toList(growable: false);
    if (requestedStatuses.isEmpty) return const [];
    for (final status in requestedStatuses) {
      SyncQueueStatus.fromDbValue(status);
    }
    final db = await database;
    final placeholders = List.filled(requestedStatuses.length, '?').join(', ');
    final rows = await db.query(
      'sync_queue',
      where: 'status IN ($placeholders) AND session_user_id = ?',
      whereArgs: [...requestedStatuses, sessionUserId],
      orderBy: 'created_at ASC',
    );
    return rows.map(SyncQueueOperation.fromMap).toList(growable: false);
  }

  /// A backup must not separate operational rows from their pending queue
  /// operations. Any owned queue row therefore blocks export/restore.
  Future<bool> hasQueueRowsForOwner(String ownerUserId) async {
    if (ownerUserId.trim().isEmpty) return false;
    final rows = await database.then((db) => db.query(
          'sync_queue',
          columns: const ['operation_id'],
          where: 'session_user_id = ?',
          whereArgs: [ownerUserId],
          limit: 1,
        ));
    return rows.isNotEmpty;
  }

  Future<int> markSyncQueueProcessing({
    required String operationId,
    required String sessionUserId,
    required DateTime startedAt,
  }) async {
    if (sessionUserId.trim().isEmpty) return 0;
    final db = await database;
    return db.update(
      'sync_queue',
      {
        'status': 'processing',
        'started_at': startedAt.toUtc().toIso8601String(),
        'last_attempt_at': startedAt.toUtc().toIso8601String(),
      },
      where: 'operation_id = ? AND status = ? AND session_user_id = ?',
      whereArgs: [operationId, 'pending', sessionUserId],
    );
  }

  Future<int> updateSyncQueueAttempt({
    required String operationId,
    required String sessionUserId,
    required int retryCount,
    required DateTime lastAttemptAt,
    DateTime? nextRetryAt,
    String? lastError,
    String? failureCode,
  }) async {
    if (retryCount < 0) {
      throw ArgumentError.value(retryCount, 'retryCount', 'cannot be negative');
    }
    if (sessionUserId.trim().isEmpty) return 0;
    final db = await database;
    return db.update(
      'sync_queue',
      {
        'retry_count': retryCount,
        'last_attempt_at': lastAttemptAt.toUtc().toIso8601String(),
        'next_retry_at': nextRetryAt?.toUtc().toIso8601String(),
        'last_error': lastError,
        'failure_code': failureCode,
      },
      where: 'operation_id = ? AND status = ? AND session_user_id = ?',
      whereArgs: [
        operationId,
        SyncQueueStatus.processing.dbValue,
        sessionUserId
      ],
    );
  }

  Future<int> scheduleSyncQueueRetry({
    required String operationId,
    required String sessionUserId,
    required int retryCount,
    required DateTime lastAttemptAt,
    required DateTime nextRetryAt,
    String? lastError,
    String? failureCode,
  }) async {
    if (retryCount < 0) {
      throw ArgumentError.value(retryCount, 'retryCount');
    }
    if (nextRetryAt.toUtc().isBefore(lastAttemptAt.toUtc())) {
      throw ArgumentError.value(nextRetryAt, 'nextRetryAt');
    }
    if (sessionUserId.trim().isEmpty) return 0;
    final db = await database;
    return db.update(
      'sync_queue',
      {
        'status': SyncQueueStatus.pending.dbValue,
        'retry_count': retryCount,
        'last_attempt_at': lastAttemptAt.toUtc().toIso8601String(),
        'next_retry_at': nextRetryAt.toUtc().toIso8601String(),
        'last_error': lastError,
        'failure_code': failureCode,
        'started_at': null,
        'completed_at': null,
      },
      where: 'operation_id = ? AND status = ? AND session_user_id = ?',
      whereArgs: [
        operationId,
        SyncQueueStatus.processing.dbValue,
        sessionUserId
      ],
    );
  }

  Future<int> updateSyncQueueStatus({
    required String operationId,
    required String sessionUserId,
    required String status,
    String? lastError,
    String? failureCode,
    DateTime? completedAt,
  }) async {
    final allowedSource = switch (status) {
      'synced' || 'failed' || 'blocked' => SyncQueueStatus.processing.dbValue,
      _ => throw ArgumentError.value(status, 'status', 'unsupported status'),
    };
    if (sessionUserId.trim().isEmpty) return 0;
    final db = await database;
    return db.update(
      'sync_queue',
      {
        'status': status,
        'last_error': lastError,
        'failure_code': failureCode,
        'completed_at': completedAt?.toUtc().toIso8601String(),
      },
      where: 'operation_id = ? AND status = ? AND session_user_id = ?',
      whereArgs: [operationId, allowedSource, sessionUserId],
    );
  }

  Future<int> requeueSyncQueueOperation(
      {required String operationId, required String sessionUserId}) async {
    if (sessionUserId.trim().isEmpty) return 0;
    final db = await database;
    return db.update(
      'sync_queue',
      {
        'status': 'pending',
        'started_at': null,
        'next_retry_at': null,
      },
      where: 'operation_id = ? AND status IN (?, ?) AND session_user_id = ?',
      whereArgs: [
        operationId,
        SyncQueueStatus.processing.dbValue,
        SyncQueueStatus.failed.dbValue,
        sessionUserId,
      ],
    );
  }

  Future<int> deleteSyncedSyncQueueOperation(
      {required String operationId, required String sessionUserId}) async {
    if (sessionUserId.trim().isEmpty) return 0;
    final db = await database;
    return db.delete(
      'sync_queue',
      where: 'operation_id = ? AND status = ? AND session_user_id = ?',
      whereArgs: [operationId, 'synced', sessionUserId],
    );
  }

  Future<List<SyncQueueOperation>> readReadySyncQueue({
    required DateTime now,
    String? sessionUserId,
    int? limit,
  }) async {
    if (limit != null && limit < 1) return const [];
    if (sessionUserId?.trim().isNotEmpty != true) return const [];
    final db = await database;
    return (await db.query(
      'sync_queue',
      where:
          'status = ? AND (next_retry_at IS NULL OR next_retry_at <= ?) AND session_user_id = ?',
      whereArgs: [
        SyncQueueStatus.pending.dbValue,
        now.toUtc().toIso8601String(),
        sessionUserId,
      ],
      orderBy: 'created_at ASC',
      limit: limit,
    ))
        .map(SyncQueueOperation.fromMap)
        .toList(growable: false);
  }

  Future<SyncQueueOperation?> claimNextReadySyncQueueOperation({
    required DateTime now,
    String? sessionUserId,
  }) async {
    if (sessionUserId?.trim().isNotEmpty != true) return null;

    final db = await database;
    return db.transaction((txn) async {
      if (sessionUserId?.trim().isNotEmpty != true) return null;
      final rows = await txn.query(
        'sync_queue',
        where:
            'status = ? AND (next_retry_at IS NULL OR next_retry_at <= ?) AND session_user_id = ?',
        whereArgs: [
          SyncQueueStatus.pending.dbValue,
          now.toUtc().toIso8601String(),
          sessionUserId,
        ],
        orderBy: 'created_at ASC',
        limit: 1,
      );
      if (rows.isEmpty) return null;

      final operationId = rows.single['operation_id'] as String;
      final startedAt = now.toUtc().toIso8601String();
      final changed = await txn.update(
        'sync_queue',
        {
          'status': SyncQueueStatus.processing.dbValue,
          'started_at': startedAt,
          'last_attempt_at': startedAt,
        },
        where: 'operation_id = ? AND status = ?',
        whereArgs: [operationId, SyncQueueStatus.pending.dbValue],
      );
      if (changed != 1) return null;

      final claimed = await txn.query(
        'sync_queue',
        where: 'operation_id = ? AND status = ?',
        whereArgs: [operationId, SyncQueueStatus.processing.dbValue],
        limit: 1,
      );
      return claimed.isEmpty
          ? null
          : SyncQueueOperation.fromMap(claimed.single);
    });
  }

  Future<int> restoreStaleProcessingSyncQueue({
    required DateTime olderThan,
    String? sessionUserId,
  }) async {
    if (sessionUserId?.trim().isNotEmpty != true) return 0;
    final db = await database;
    return db.update(
      'sync_queue',
      {
        'status': SyncQueueStatus.pending.dbValue,
        'started_at': null,
        'next_retry_at': null,
      },
      where:
          'status = ? AND started_at IS NOT NULL AND started_at < ? AND session_user_id = ?',
      whereArgs: [
        SyncQueueStatus.processing.dbValue,
        olderThan.toUtc().toIso8601String(),
        sessionUserId,
      ],
    );
  }

  Future<int> retryFailedSyncQueueOperation(
      {required String operationId, required String sessionUserId}) async {
    if (sessionUserId.trim().isEmpty) return 0;
    final db = await database;
    return db.update(
      'sync_queue',
      {
        'status': SyncQueueStatus.pending.dbValue,
        'retry_count': 0,
        'started_at': null,
        'next_retry_at': null,
        'last_attempt_at': null,
        'last_error': null,
        'failure_code': null,
        'completed_at': null,
      },
      where: 'operation_id = ? AND status = ? AND session_user_id = ?',
      whereArgs: [operationId, SyncQueueStatus.failed.dbValue, sessionUserId],
    );
  }

  Future<int> retryBlockedSyncQueueOperation(
      {required String operationId, required String sessionUserId}) async {
    if (sessionUserId.trim().isEmpty) return 0;
    final db = await database;
    return db.update(
      'sync_queue',
      {
        'status': SyncQueueStatus.pending.dbValue,
        'retry_count': 0,
        'started_at': null,
        'next_retry_at': null,
        'last_attempt_at': null,
        'last_error': null,
        'failure_code': null,
        'completed_at': null,
      },
      where: 'operation_id = ? AND status = ? AND session_user_id = ?',
      whereArgs: [operationId, SyncQueueStatus.blocked.dbValue, sessionUserId],
    );
  }
}

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  return LocalDatabase.instance;
});
