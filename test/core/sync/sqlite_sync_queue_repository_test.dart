import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/sync/data/sqlite_sync_queue_repository.dart';
import 'package:rawdat_al_quran/core/sync/domain/sync_queue_operation.dart';

void main() {
  late Directory directory;
  late LocalDatabase database;
  late SqliteSyncQueueRepository repository;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('sync_repository_');
    database = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${directory.path}${Platform.pathSeparator}queue.db',
    );
    repository = SqliteSyncQueueRepository(database);
  });

  tearDown(() async {
    await database.close();
    if (directory.existsSync()) await directory.delete(recursive: true);
  });

  Future<void> insert({
    required String id,
    required String status,
    String? nextRetryAt,
    String? startedAt,
    String? sessionUserId = 'user-1',
    String createdAt = '2026-01-02T09:01:00.000Z',
  }) async {
    final db = await database.database;
    await db.insert('sync_queue', {
      'operation_id': id,
      'entity_type': 'memorization',
      'entity_id': id,
      'operation_type': 'insert',
      'payload': '{"id":"$id"}',
      'recorded_at_device': '2026-01-02T09:00:00.000Z',
      'status': status,
      'retry_count': 0,
      'last_error': null,
      'created_at': createdAt,
      'next_retry_at': nextRetryAt,
      'started_at': startedAt,
      'session_user_id': sessionUserId,
    });
  }

  test('reads ready operations in created order and respects limit', () async {
    await insert(
      id: 'later',
      status: 'pending',
      createdAt: '2026-01-02T09:02:00.000Z',
    );
    await insert(
        id: 'future',
        status: 'pending',
        nextRetryAt: '2026-01-03T00:00:00.000Z');
    await insert(
      id: 'earlier',
      status: 'pending',
      createdAt: '2026-01-02T09:01:00.000Z',
    );
    await insert(id: 'failed', status: 'failed');

    final ready = await repository.readReady(
      now: DateTime.utc(2026, 1, 2, 12),
      sessionUserId: 'user-1',
      limit: 1,
    );

    expect(ready, hasLength(1));
    expect(ready.single.operationId, 'earlier');
    expect(ready.single.payload, '{"id":"earlier"}');
  });

  test('readReady and stale recovery are exact-match by session owner',
      () async {
    await insert(id: 'owner-a', status: 'pending', sessionUserId: 'user-a');
    await insert(id: 'owner-b', status: 'pending', sessionUserId: 'user-b');
    await insert(id: 'legacy', status: 'pending', sessionUserId: null);
    expect(
      (await repository.readReady(
        now: DateTime.utc(2026, 1, 2, 12),
        sessionUserId: 'user-a',
      ))
          .map((operation) => operation.operationId),
      ['owner-a'],
    );

    await insert(
      id: 'stale-a',
      status: 'processing',
      startedAt: '2026-01-02T11:00:00.000Z',
      sessionUserId: 'user-a',
    );
    await insert(
      id: 'stale-b',
      status: 'processing',
      startedAt: '2026-01-02T11:00:00.000Z',
      sessionUserId: 'user-b',
    );
    await insert(
      id: 'stale-legacy',
      status: 'processing',
      startedAt: '2026-01-02T11:00:00.000Z',
      sessionUserId: null,
    );
    expect(
      await repository.restoreStale(
        olderThan: DateTime.utc(2026, 1, 2, 11, 50),
        sessionUserId: 'user-a',
      ),
      1,
    );
    final db = await database.database;
    final staleA = await db
        .query('sync_queue', where: 'operation_id = ?', whereArgs: ['stale-a']);
    final staleB = await db
        .query('sync_queue', where: 'operation_id = ?', whereArgs: ['stale-b']);
    final staleLegacy = await db.query('sync_queue',
        where: 'operation_id = ?', whereArgs: ['stale-legacy']);
    expect(staleA.single['status'], 'pending');
    expect(staleB.single['status'], 'processing');
    expect(staleLegacy.single['status'], 'processing');
  });

  test('claims one pending operation atomically', () async {
    await insert(id: 'one', status: 'pending');

    final claimed = await repository.claimNext(
      now: DateTime.utc(2026, 1, 2, 12),
      sessionUserId: 'user-1',
    );
    final second = await repository.claimNext(
      now: DateTime.utc(2026, 1, 2, 12),
      sessionUserId: 'user-1',
    );

    expect(claimed?.operationId, 'one');
    expect(claimed?.status, SyncQueueStatus.processing);
    expect(second, isNull);
  });

  test('claims distinct ready operations concurrently', () async {
    await insert(
      id: 'first',
      status: 'pending',
      createdAt: '2026-01-02T09:01:00.000Z',
    );
    await insert(
      id: 'second',
      status: 'pending',
      createdAt: '2026-01-02T09:02:00.000Z',
    );
    final claimTime = DateTime.utc(2026, 1, 2, 12);

    final claims = await Future.wait([
      repository.claimNext(now: claimTime, sessionUserId: 'user-1'),
      repository.claimNext(now: claimTime, sessionUserId: 'user-1'),
    ]);
    final claimed = claims.whereType<SyncQueueOperation>().toList();

    expect(claimed, hasLength(2));
    expect(
      claimed.map((operation) => operation.operationId).toSet(),
      {'first', 'second'},
    );

    for (final operation in claimed) {
      expect(operation.status, SyncQueueStatus.processing);
      expect(operation.startedAt, claimTime);
      expect(operation.lastAttemptAt, claimTime);
    }
  });

  test('does not claim failed, blocked, or processing operations', () async {
    await insert(id: 'failed', status: 'failed');
    await insert(id: 'blocked', status: 'blocked');
    await insert(id: 'processing', status: 'processing');

    expect(
      await repository.claimNext(
        now: DateTime.utc(2026, 1, 2, 12),
        sessionUserId: 'user-1',
      ),
      isNull,
    );
  });

  test('restores only processing operations older than ten minutes', () async {
    await insert(
      id: 'old',
      status: 'processing',
      startedAt: '2026-01-02T11:00:00.000Z',
    );
    await insert(
      id: 'recent',
      status: 'processing',
      startedAt: '2026-01-02T11:55:00.000Z',
    );

    final changed = await repository.restoreStale(
      olderThan: DateTime.utc(2026, 1, 2, 11, 50),
      sessionUserId: 'user-1',
    );

    expect(changed, 1);
    final ready = await repository.readReady(
      now: DateTime.utc(2026, 1, 2, 12),
      sessionUserId: 'user-1',
    );
    expect(ready.map((item) => item.operationId), ['old']);
  });

  test('retries failed manually but rejects pending and blocked', () async {
    await insert(id: 'failed', status: 'failed');
    await insert(id: 'pending', status: 'pending');
    await insert(id: 'blocked', status: 'blocked');

    expect(
        await repository.retryFailed(
            operationId: 'failed', sessionUserId: 'user-1'),
        1);
    expect(
        await repository.retryFailed(
            operationId: 'pending', sessionUserId: 'user-1'),
        0);
    expect(
        await repository.retryFailed(
            operationId: 'blocked', sessionUserId: 'user-1'),
        0);
  });

  test('updates attempts and uses processing-only terminal transitions',
      () async {
    await insert(id: 'one', status: 'processing');

    expect(
      await repository.updateAttempt(
        operationId: 'one',
        sessionUserId: 'user-1',
        retryCount: 1,
        lastAttemptAt: DateTime.utc(2026, 1, 2, 12),
        nextRetryAt: DateTime.utc(2026, 1, 2, 12, 1),
        lastError: 'timeout',
        failureCode: 'temporary',
      ),
      1,
    );
    expect(
        await repository.markFailed(
          operationId: 'one',
          sessionUserId: 'user-1',
          lastError: 'failed',
          failureCode: 'permanent',
          completedAt: DateTime.utc(2026, 1, 2, 12, 2),
        ),
        1);
    expect(
        await repository.markSynced(
            operationId: 'one', sessionUserId: 'user-1'),
        0);
    expect(
        await repository.deleteSynced(
            operationId: 'one', sessionUserId: 'user-1'),
        0);
  });

  test('deletes synced only', () async {
    await insert(id: 'synced', status: 'synced');
    await insert(id: 'pending', status: 'pending');

    expect(
        await repository.deleteSynced(
            operationId: 'synced', sessionUserId: 'user-1'),
        1);
    expect(
        await repository.deleteSynced(
            operationId: 'pending', sessionUserId: 'user-1'),
        0);
  });

  test('queue mutations reject a different session owner', () async {
    await insert(
        id: 'processing', status: 'processing', sessionUserId: 'user-1');
    expect(
      await repository.markFailed(
        operationId: 'processing',
        sessionUserId: 'user-2',
      ),
      0,
    );
    expect(
      await repository.updateAttempt(
        operationId: 'processing',
        sessionUserId: 'user-2',
        retryCount: 1,
        lastAttemptAt: DateTime.utc(2026, 1, 2, 12),
      ),
      0,
    );
  });
}
