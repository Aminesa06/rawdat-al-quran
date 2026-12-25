import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';

void main() {
  final databases = <LocalDatabase>[];

  setUpAll(() {
    sqfliteFfiInit();
  });

  tearDown(() async {
    for (final database in databases) {
      await database.close();
    }
    databases.clear();
  });

  Future<ScopedLocalDatabase> createScope() async {
    final database = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    databases.add(database);
    return ScopedLocalDatabase(
      database,
      'user-a',
    );
  }

  Map<String, Object?> queueValues({String? sessionUserId}) => {
        'operation_id': 'operation-1',
        'entity_type': 'attendance',
        'entity_id': 'attendance-1',
        'operation_type': 'insert',
        'payload': '{}',
        'recorded_at_device': '2026-01-01T00:00:00.000Z',
        'status': 'pending',
        'retry_count': 0,
        'created_at': '2026-01-01T00:00:00.000Z',
        'session_user_id': sessionUserId,
      };

  test('queue insertion is owner-bound and atomic with operational mutation',
      () async {
    final scope = await createScope();

    await scope.transaction((transaction) async {
      await transaction.insert('local_groups', {
        'id': 'group-1',
        'name': 'Group',
        'gender': 'male',
        'updated_at': '2026-01-01T00:00:00.000Z',
      });
      await transaction.insertSyncQueueOperation(
        queueValues(sessionUserId: 'user-a'),
      );
    });

    final groups = await scope.query('local_groups');
    expect(groups, hasLength(1));
  });

  test('invalid queue identity rolls back the operational mutation', () async {
    final scope = await createScope();

    await expectLater(
      scope.transaction((transaction) async {
        await transaction.insert('local_groups', {
          'id': 'group-1',
          'name': 'Group',
          'gender': 'male',
          'updated_at': '2026-01-01T00:00:00.000Z',
        });
        await transaction.insertSyncQueueOperation(queueValues());
      }),
      throwsA(isA<StateError>()),
    );

    expect(await scope.query('local_groups'), isEmpty);
  });

  test('queue API rejects a mismatched owner without changing queue data',
      () async {
    final scope = await createScope();

    await expectLater(
      scope.transaction((transaction) async {
        await transaction.insertSyncQueueOperation(
          queueValues(sessionUserId: 'user-b'),
        );
      }),
      throwsA(isA<StateError>()),
    );
  });

  test('queue API rejects missing recorded_at_device and rolls back', () async {
    final scope = await createScope();
    final values = queueValues(sessionUserId: 'user-a')
      ..remove('recorded_at_device');

    await expectLater(
      scope.transaction((transaction) async {
        await transaction.insert('local_groups', {
          'id': 'group-1',
          'name': 'Group',
          'gender': 'male',
          'updated_at': '2026-01-01T00:00:00.000Z',
        });
        await transaction.insertSyncQueueOperation(values);
      }),
      throwsA(
        predicate(
          (error) => error.toString().contains(
              'NOT NULL constraint failed: sync_queue.recorded_at_device'),
        ),
      ),
    );

    expect(await scope.query('local_groups'), isEmpty);
    final db = await databases.last.database;
    expect(await db.query('sync_queue'), isEmpty);
  });

  test('queue acknowledgement cannot delete another owner operation', () async {
    final database = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: inMemoryDatabasePath,
    );
    databases.add(database);
    final ownerA = ScopedLocalDatabase(database, 'user-a');
    final ownerB = ScopedLocalDatabase(database, 'user-b');
    final db = await database.database;
    await db.insert('sync_queue', {
      ...queueValues(sessionUserId: 'user-a'),
      'operation_id': 'a-operation',
    });
    await db.insert('sync_queue', {
      ...queueValues(sessionUserId: 'user-b'),
      'operation_id': 'b-operation',
    });

    await ownerA.transaction((transaction) async {
      expect(await transaction.acknowledgeSyncQueueOperation('b-operation'), 0);
    });
    expect((await db.query('sync_queue')).map((row) => row['operation_id']),
        containsAll(['a-operation', 'b-operation']));

    await ownerB.transaction((transaction) async {
      expect(await transaction.acknowledgeSyncQueueOperation('b-operation'), 1);
    });
  });
}
