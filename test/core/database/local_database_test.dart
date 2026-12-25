import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';

void main() {
  late Directory directory;
  late LocalDatabase database;
  Database? legacyDatabase;
  LocalDatabase? migrationDatabase;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('rawdat_sync_queue_');
    database = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${directory.path}${Platform.pathSeparator}queue.db',
    );
  });

  tearDown(() async {
    Object? cleanupError;
    StackTrace? cleanupStack;

    Future<void> closeSafely(Future<void> Function() close) async {
      try {
        await close();
      } catch (error, stack) {
        cleanupError ??= error;
        cleanupStack ??= stack;
      }
    }

    try {
      await closeSafely(
        () => migrationDatabase?.close() ?? Future<void>.value(),
      );
    } finally {
      try {
        await closeSafely(
          () => legacyDatabase?.close() ?? Future<void>.value(),
        );
      } finally {
        try {
          await closeSafely(() => database.close());
        } finally {
          if (directory.existsSync()) {
            await directory.delete(recursive: true);
          }
        }
      }
    }

    if (cleanupError != null) {
      Error.throwWithStackTrace(cleanupError!, cleanupStack!);
    }
  });

  Future<void> insertOperation({
    required String id,
    String status = 'pending',
    String payload = '{"legacy":true}',
  }) async {
    final db = await database.database;
    await db.insert('sync_queue', {
      'operation_id': id,
      'entity_type': 'memorization',
      'entity_id': 'entity_$id',
      'operation_type': 'insert',
      'payload': payload,
      'recorded_at_device': '2026-01-02T09:00:00.000Z',
      'status': status,
      'retry_count': 0,
      'last_error': null,
      'created_at': '2026-01-02T09:01:00.000Z',
      'session_user_id': 'user-1',
    });
  }

  Future<String?> readStatus(String id) async {
    final rows = await (await database.database).query(
      'sync_queue',
      columns: ['status'],
      where: 'operation_id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.single['status'] as String?;
  }

  Future<Map<String, Object?>?> readOperation(String id) async {
    final rows = await (await database.database).query(
      'sync_queue',
      where: 'operation_id = ?',
      whereArgs: [id],
    );
    return rows.isEmpty ? null : rows.single;
  }

  test('returns an empty list for a new database', () async {
    expect(await database.readSyncQueue(sessionUserId: 'user-1'), isEmpty);
  });

  test('opens the real current sync_queue schema', () async {
    final rows = await (await database.database)
        .rawQuery('PRAGMA table_info(sync_queue)');
    final columns = rows.map((row) => row['name']).toSet();

    expect(
        columns,
        containsAll([
          'operation_id',
          'payload',
          'session_user_id',
          'started_at',
          'payload_version',
        ]));
  });

  test('reads pending operations and filters by requested states', () async {
    await insertOperation(id: 'pending');
    await insertOperation(id: 'failed', status: 'failed');

    expect(
        (await database.readSyncQueue(sessionUserId: 'user-1'))
            .map((item) => item.operationId),
        ['pending']);
    expect(
      (await database
              .readSyncQueue(statuses: ['failed'], sessionUserId: 'user-1'))
          .single
          .operationId,
      'failed',
    );
    expect(await database.readSyncQueue(statuses: [], sessionUserId: 'user-1'),
        isEmpty);
  });

  test('rejects unknown requested status', () async {
    expect(
      () => database
          .readSyncQueue(statuses: ['unknown'], sessionUserId: 'user-1'),
      throwsFormatException,
    );
  });

  test('opens every current table and owner-scoped index', () async {
    final db = await database.database;
    final tables = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    ))
        .map((row) => row['name'])
        .toSet();

    expect(
      tables,
      containsAll([
        'local_profile',
        'local_groups',
        'local_group_instructors',
        'local_students',
        'local_weekly_schedules',
        'local_sessions',
        'local_attendance',
        'local_memorization',
        'local_ratings',
        'local_app_settings',
        'cache_quarantine',
        'sync_queue',
      ]),
    );

    final indexes = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index'",
    ))
        .map((row) => row['name'])
        .toSet();
    expect(
      indexes,
      containsAll([
        'idx_local_students_group',
        'idx_local_group_instructors_instructor',
        'idx_cache_quarantine_source',
        'idx_cache_quarantine_status',
      ]),
    );
  });

  test('claims pending exactly once', () async {
    await insertOperation(id: 'one');
    final started = DateTime.utc(2026, 1, 2, 10);

    expect(
      await database.markSyncQueueProcessing(
          operationId: 'one', sessionUserId: 'user-1', startedAt: started),
      1,
    );
    expect(
      await database.markSyncQueueProcessing(
          operationId: 'one', sessionUserId: 'user-1', startedAt: started),
      0,
    );
    expect(await readStatus('one'), 'processing');
  });

  test('updates retry metadata only for processing operations', () async {
    await insertOperation(id: 'processing', status: 'processing');
    await insertOperation(id: 'pending');

    expect(
      await database.updateSyncQueueAttempt(
        operationId: 'processing',
        sessionUserId: 'user-1',
        retryCount: 2,
        lastAttemptAt: DateTime.utc(2026, 1, 2, 10),
        nextRetryAt: DateTime.utc(2026, 1, 2, 10, 1),
        lastError: 'temporary',
        failureCode: 'timeout',
      ),
      1,
    );
    final updated = await readOperation('processing');
    expect(updated?['retry_count'], 2);
    expect(updated?['last_attempt_at'], '2026-01-02T10:00:00.000Z');
    expect(updated?['next_retry_at'], '2026-01-02T10:01:00.000Z');
    expect(updated?['last_error'], 'temporary');
    expect(updated?['failure_code'], 'timeout');

    final pendingBefore = await readOperation('pending');
    expect(
      await database.updateSyncQueueAttempt(
        operationId: 'pending',
        sessionUserId: 'user-1',
        retryCount: 2,
        lastAttemptAt: DateTime.utc(2026, 1, 2, 10),
      ),
      0,
    );
    expect(await readOperation('pending'), pendingBefore);
    expect(
      () => database.updateSyncQueueAttempt(
        operationId: 'processing',
        sessionUserId: 'user-1',
        retryCount: -1,
        lastAttemptAt: DateTime.utc(2026, 1, 2, 10),
      ),
      throwsArgumentError,
    );
  });

  test('allows terminal transitions only from processing', () async {
    await insertOperation(id: 'synced_source', status: 'processing');
    await insertOperation(id: 'failed_source', status: 'processing');
    await insertOperation(id: 'blocked_source', status: 'processing');
    await insertOperation(id: 'pending_source');

    expect(
      await database.updateSyncQueueStatus(
        operationId: 'synced_source',
        sessionUserId: 'user-1',
        status: 'synced',
        completedAt: DateTime.utc(2026, 1, 2, 10),
        lastError: 'none',
        failureCode: 'none',
      ),
      1,
    );
    expect(
      await database.updateSyncQueueStatus(
        operationId: 'failed_source',
        sessionUserId: 'user-1',
        status: 'failed',
        completedAt: DateTime.utc(2026, 1, 2, 10, 1),
        lastError: 'server failure',
        failureCode: 'http_500',
      ),
      1,
    );
    expect(
      await database.updateSyncQueueStatus(
        operationId: 'blocked_source',
        sessionUserId: 'user-1',
        status: 'blocked',
        completedAt: DateTime.utc(2026, 1, 2, 10, 2),
        lastError: 'not allowed',
        failureCode: 'rls_denied',
      ),
      1,
    );
    expect((await readOperation('synced_source'))?['status'], 'synced');
    expect((await readOperation('synced_source'))?['completed_at'],
        '2026-01-02T10:00:00.000Z');
    expect((await readOperation('synced_source'))?['last_error'], 'none');
    expect((await readOperation('synced_source'))?['failure_code'], 'none');
    expect((await readOperation('failed_source'))?['status'], 'failed');
    expect((await readOperation('failed_source'))?['completed_at'],
        '2026-01-02T10:01:00.000Z');
    expect((await readOperation('failed_source'))?['last_error'],
        'server failure');
    expect((await readOperation('failed_source'))?['failure_code'], 'http_500');
    expect((await readOperation('blocked_source'))?['status'], 'blocked');
    expect((await readOperation('blocked_source'))?['completed_at'],
        '2026-01-02T10:02:00.000Z');
    expect(
        (await readOperation('blocked_source'))?['last_error'], 'not allowed');
    expect(
        (await readOperation('blocked_source'))?['failure_code'], 'rls_denied');

    final pendingBefore = await readOperation('pending_source');
    expect(
        await database.updateSyncQueueStatus(
            operationId: 'pending_source',
            sessionUserId: 'user-1',
            status: 'failed'),
        0);
    expect(await readOperation('pending_source'), pendingBefore);
    expect(
      () => database.updateSyncQueueStatus(
          operationId: 'pending_source',
          sessionUserId: 'user-1',
          status: 'pending'),
      throwsArgumentError,
    );
  });

  test('requeues processing and failed operations', () async {
    await insertOperation(id: 'processing', status: 'processing');
    await insertOperation(id: 'failed', status: 'failed');
    await insertOperation(id: 'blocked', status: 'blocked');

    expect(
        await database.requeueSyncQueueOperation(
            operationId: 'processing', sessionUserId: 'user-1'),
        1);
    expect(
        await database.requeueSyncQueueOperation(
            operationId: 'failed', sessionUserId: 'user-1'),
        1);
    expect(
        await database.requeueSyncQueueOperation(
            operationId: 'blocked', sessionUserId: 'user-1'),
        0);
    expect(await readStatus('processing'), 'pending');
    expect(await readStatus('failed'), 'pending');
  });

  test('deletes synced only', () async {
    for (final status in [
      'synced',
      'pending',
      'processing',
      'failed',
      'blocked'
    ]) {
      await insertOperation(id: status, status: status);
    }

    expect(
        await database.deleteSyncedSyncQueueOperation(
            operationId: 'synced', sessionUserId: 'user-1'),
        1);
    for (final status in ['pending', 'processing', 'failed', 'blocked']) {
      expect(
          await database.deleteSyncedSyncQueueOperation(
              operationId: status, sessionUserId: 'user-1'),
          0);
    }
  });

  test('shares one database with concurrent open requests', () async {
    final results = await Future.wait([
      database.database,
      database.database,
      database.database,
      database.database,
    ]);

    expect(identical(results[0], results[1]), isTrue);
    expect(identical(results[0], results[2]), isTrue);
    expect(identical(results[0], results[3]), isTrue);
  });

  test('supports concurrent close calls and reopening', () async {
    final first = await database.database;

    await Future.wait([database.close(), database.close()]);

    final second = await database.database;
    expect(identical(first, second), isFalse);
    expect(second.isOpen, isTrue);
  });

  test('preserves queue data after close and reopen', () async {
    await insertOperation(id: 'persistent', payload: '{"keep":true}');

    await database.close();
    final reopened = await database.readSyncQueue(sessionUserId: 'user-1');

    expect(reopened.single.operationId, 'persistent');
    expect(reopened.single.payload, '{"keep":true}');
  });

  test('migrates a real schema 3 queue to schema 7', () async {
    final path = '${directory.path}${Platform.pathSeparator}schema_3_queue.db';

    legacyDatabase = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE sync_queue (
              operation_id TEXT PRIMARY KEY,
              entity_type TEXT NOT NULL,
              entity_id TEXT NOT NULL,
              operation_type TEXT NOT NULL,
              payload TEXT NOT NULL,
              recorded_at_device TEXT NOT NULL,
              status TEXT NOT NULL DEFAULT 'pending',
              retry_count INTEGER NOT NULL DEFAULT 0,
              last_error TEXT,
              created_at TEXT NOT NULL
            )
          ''');
        },
      ),
    );

    await legacyDatabase!.insert('sync_queue', {
      'operation_id': 'legacy_migration_1',
      'entity_type': 'memorization',
      'entity_id': 'student_1',
      'operation_type': 'insert',
      'payload': '{"migration":"preserve-me"}',
      'recorded_at_device': '2026-01-02T09:00:00.000Z',
      'status': 'pending',
      'retry_count': 4,
      'last_error': 'offline-before-migration',
      'created_at': '2026-01-02T09:01:00.000Z',
    });
    await legacyDatabase!.close();
    legacyDatabase = null;

    migrationDatabase = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: path,
    );
    final upgraded = await migrationDatabase!.database;

    final versionRows = await upgraded.rawQuery('PRAGMA user_version');
    expect(versionRows.single.values.single, 7);

    final tableInfo = await upgraded.rawQuery('PRAGMA table_info(sync_queue)');
    final columns = tableInfo.map((row) => row['name']).toSet();
    expect(
        columns,
        containsAll([
          'session_user_id',
          'started_at',
          'next_retry_at',
          'last_attempt_at',
          'completed_at',
          'failure_code',
          'payload_version',
        ]));

    final operationalTables = (await upgraded.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    ))
        .map((row) => row['name'])
        .toSet();
    expect(
      operationalTables,
      containsAll([
        'local_groups',
        'local_group_instructors',
        'local_students',
        'local_weekly_schedules',
        'local_sessions',
        'local_attendance',
        'local_memorization',
        'local_ratings',
        'cache_quarantine',
      ]),
    );

    final indexes = await upgraded.rawQuery('PRAGMA index_list(sync_queue)');
    expect(
      indexes.any((row) => row['name'] == 'idx_sync_queue_ready'),
      isTrue,
    );

    final rows = await upgraded.query(
      'sync_queue',
      where: 'operation_id = ?',
      whereArgs: ['legacy_migration_1'],
    );
    expect(rows, hasLength(1));
    expect(rows.single['operation_id'], 'legacy_migration_1');
    expect(rows.single['entity_type'], 'memorization');
    expect(rows.single['entity_id'], 'student_1');
    expect(rows.single['operation_type'], 'insert');
    expect(rows.single['payload'], '{"migration":"preserve-me"}');
    expect(rows.single['recorded_at_device'], '2026-01-02T09:00:00.000Z');
    expect(rows.single['status'], 'pending');
    expect(rows.single['retry_count'], 4);
    expect(rows.single['last_error'], 'offline-before-migration');
    expect(rows.single['created_at'], '2026-01-02T09:01:00.000Z');
    expect(rows.single['session_user_id'], isNull);
    expect(rows.single['started_at'], isNull);
    expect(rows.single['next_retry_at'], isNull);
    expect(rows.single['last_attempt_at'], isNull);
    expect(rows.single['completed_at'], isNull);
    expect(rows.single['failure_code'], isNull);
    expect(rows.single['payload_version'], 1);

    await migrationDatabase!.close();
    migrationDatabase = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: path,
    );
    final reopened = await migrationDatabase!.database;
    final reopenedRows = await reopened.query('sync_queue');
    final reopenedVersionRows = await reopened.rawQuery('PRAGMA user_version');
    expect(reopenedVersionRows.single.values.single, 7);
    expect(reopenedRows, hasLength(1));
    expect(reopenedRows.single['operation_id'], 'legacy_migration_1');
    expect(reopenedRows.single['payload_version'], 1);

    final reopenedIndexes =
        await reopened.rawQuery('PRAGMA index_list(sync_queue)');
    expect(
      reopenedIndexes.any((row) => row['name'] == 'idx_sync_queue_ready'),
      isTrue,
    );
  });

  test('migrates schema 5 with missing operational tables to schema 7',
      () async {
    final path = '${directory.path}${Platform.pathSeparator}schema_5.db';

    legacyDatabase = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE cache_quarantine (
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
          ''');
          await db.execute('''
            CREATE TABLE local_groups (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL
            )
          ''');
          await db.insert('local_groups', {
            'id': 'schema-5-legacy-group',
            'name': 'Legacy schema 5 group',
          });
        },
      ),
    );
    await legacyDatabase!.close();
    legacyDatabase = null;

    migrationDatabase = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: path,
    );
    final upgraded = await migrationDatabase!.database;

    expect(
      (await upgraded.rawQuery('PRAGMA user_version')).single.values.single,
      7,
    );
    expect(await upgraded.query('local_groups'), isEmpty);
    final quarantine = await upgraded.query(
      'cache_quarantine',
      where: 'source_table = ?',
      whereArgs: ['local_groups'],
    );
    expect(quarantine, hasLength(1));
    expect(quarantine.single['candidate_owner_id'], isNull);
    expect(
      jsonDecode(quarantine.single['original_row']! as String)['id'],
      'schema-5-legacy-group',
    );

    final tables = (await upgraded.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    ))
        .map((row) => row['name'])
        .toSet();
    expect(
      tables,
      containsAll([
        'local_groups',
        'local_group_instructors',
        'local_students',
        'local_weekly_schedules',
        'local_sessions',
        'local_attendance',
        'local_memorization',
        'local_ratings',
      ]),
    );
  });
}
