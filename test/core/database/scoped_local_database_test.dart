import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:rawdat_al_quran/core/database/local_database.dart';
import 'package:rawdat_al_quran/core/database/scoped_local_database.dart';

void main() {
  late Directory directory;
  late LocalDatabase database;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('rawdat_scope_');
    database = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: '${directory.path}${Platform.pathSeparator}cache.db',
    );
  });

  tearDown(() async {
    await database.close();
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  });

  Map<String, Object?> group(String id, String name) => {
        'id': id,
        'name': name,
        'gender': 'boys',
        'secondary_supervisor_id': null,
        'updated_at': '2026-01-01T00:00:00.000Z',
      };

  test('operational rows are isolated for two owners', () async {
    final ownerA = ScopedLocalDatabase(database, 'user-a');
    final ownerB = ScopedLocalDatabase(database, 'user-b');

    await ownerA.insert('local_groups', group('group-1', 'A copy'));
    await ownerB.insert('local_groups', group('group-1', 'B copy'));

    expect((await ownerA.query('local_groups')).single['name'], 'A copy');
    expect((await ownerB.query('local_groups')).single['name'], 'B copy');

    await ownerA.update(
      'local_groups',
      {'name': 'A updated'},
      where: 'id = ?',
      whereArgs: ['group-1'],
    );
    expect((await ownerB.query('local_groups')).single['name'], 'B copy');

    await ownerA.delete(
      'local_groups',
      where: 'id = ?',
      whereArgs: ['group-1'],
    );
    expect(await ownerA.query('local_groups'), isEmpty);
    expect(await ownerB.query('local_groups'), hasLength(1));
  });

  test('a mismatched owner is rejected instead of being rewritten', () async {
    final ownerA = ScopedLocalDatabase(database, 'user-a');
    final mismatched = group('group-1', 'A');
    mismatched['owner_user_id'] = 'user-b';

    await expectLater(
      ownerA.insert('local_groups', mismatched),
      throwsA(isA<StateError>()),
    );
  });

  test('invalidating a scope prevents later mutations', () async {
    final ownerA = ScopedLocalDatabase(database, 'user-a');
    ownerA.invalidate();

    await expectLater(
      ownerA.insert('local_groups', group('group-1', 'A')),
      throwsA(isA<StateError>()),
    );
    expect(await database.database.then((db) => db.query('local_groups')),
        isEmpty);
  });

  test('scope rejects blank and whitespace owners', () {
    expect(
      () => ScopedLocalDatabase(database, ''),
      throwsArgumentError,
    );
    expect(
      () => ScopedLocalDatabase(database, '   '),
      throwsArgumentError,
    );
  });

  test('known joins enforce the same owner on both sides', () async {
    final ownerA = ScopedLocalDatabase(database, 'user-a');
    final ownerB = ScopedLocalDatabase(database, 'user-b');

    await ownerA.insert('local_groups', group('group-1', 'A'));
    await ownerB.insert('local_groups', group('group-1', 'B'));
    await ownerA.insert('local_group_instructors', {
      'group_id': 'group-1',
      'instructor_id': 'instructor-1',
      'role_type': 'primary',
      'assigned_at': '2026-01-01T00:00:00.000Z',
    });
    await ownerB.insert('local_group_instructors', {
      'group_id': 'group-1',
      'instructor_id': 'instructor-1',
      'role_type': 'primary',
      'assigned_at': '2026-01-01T00:00:00.000Z',
    });

    expect(
      (await ownerA.readGroupsForInstructor('instructor-1')).single['name'],
      'A',
    );
    expect(
      (await ownerB.readGroupsForInstructor('instructor-1')).single['name'],
      'B',
    );
  });

  test('local profiles remain available for multiple users', () async {
    final db = await database.database;
    await db.insert('local_profile', {
      'id': 'user-a',
      'username': 'a',
      'full_name': 'User A',
      'role': 'instructor',
      'is_active': 1,
      'session_version': 1,
      'updated_at': '2026-01-01T00:00:00.000Z',
    });
    await db.insert('local_profile', {
      'id': 'user-b',
      'username': 'b',
      'full_name': 'User B',
      'role': 'instructor',
      'is_active': 1,
      'session_version': 1,
      'updated_at': '2026-01-01T00:00:00.000Z',
    });

    expect(await db.query('local_profile'), hasLength(2));
  });

  test('device settings remain outside operational owner scope', () async {
    final db = await database.database;
    await db.insert('local_app_settings', {
      'key': 'maintenance_mode',
      'value': 'false',
      'updated_at': '2026-01-01T00:00:00.000Z',
    });

    final ownerA = ScopedLocalDatabase(database, 'user-a');
    final ownerB = ScopedLocalDatabase(database, 'user-b');
    expect((await db.query('local_app_settings')).single['value'], 'false');
    expect(await ownerA.query('local_groups'), isEmpty);
    expect(await ownerB.query('local_groups'), isEmpty);
  });

  test('mixed-owner batch operations are rejected', () async {
    final ownerA = ScopedLocalDatabase(database, 'user-a');
    final batch = ownerA.batch();
    final mismatched = group('group-1', 'A');
    mismatched['owner_user_id'] = 'user-b';

    expect(
      () => batch.insert('local_groups', mismatched),
      throwsA(isA<StateError>()),
    );
  });

  test('schema 4 legacy operational rows are quarantined during M5 and M6',
      () async {
    final path = '${directory.path}${Platform.pathSeparator}legacy.db';
    final legacy = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, _) async {
          await db.execute(
            'CREATE TABLE local_groups (id TEXT PRIMARY KEY, name TEXT)',
          );
          await db.execute(
            'CREATE TABLE local_group_instructors ('
            'group_id TEXT NOT NULL, instructor_id TEXT NOT NULL, '
            'PRIMARY KEY (group_id, instructor_id))',
          );
          await db.execute(
            'CREATE TABLE local_students (id TEXT PRIMARY KEY, student_code TEXT)',
          );
          await db.execute(
            'CREATE TABLE local_weekly_schedules ('
            'id TEXT PRIMARY KEY, group_id TEXT, week_start_date TEXT)',
          );
          await db.execute(
            'CREATE TABLE local_sessions (id TEXT PRIMARY KEY, group_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE local_attendance ('
            'id TEXT PRIMARY KEY, session_id TEXT, student_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE local_memorization (id TEXT PRIMARY KEY)',
          );
          await db.execute(
            'CREATE TABLE local_ratings ('
            'id TEXT PRIMARY KEY, session_id TEXT, student_id TEXT)',
          );
          await db.execute(
            'CREATE TABLE local_profile (id TEXT PRIMARY KEY, full_name TEXT)',
          );
          await db.execute(
            'CREATE TABLE local_app_settings ('
            'key TEXT PRIMARY KEY, value TEXT NOT NULL)',
          );
          await db.execute(
            'CREATE TABLE sync_queue ('
            'operation_id TEXT PRIMARY KEY, entity_type TEXT NOT NULL, '
            'entity_id TEXT NOT NULL, operation_type TEXT NOT NULL, '
            'payload TEXT NOT NULL, status TEXT NOT NULL, retry_count INTEGER NOT NULL, '
            'session_user_id TEXT, created_at TEXT NOT NULL, started_at TEXT, '
            'next_retry_at TEXT, last_attempt_at TEXT, completed_at TEXT, '
            'last_error TEXT, failure_code TEXT, payload_version INTEGER NOT NULL)',
          );
          await db
              .insert('local_groups', {'id': 'legacy-group', 'name': 'Legacy'});
        },
      ),
    );
    await legacy.close();

    final migrated = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: path,
    );
    final db = await migrated.database;
    final quarantined = await db.query(
      'cache_quarantine',
      where: 'source_table = ?',
      whereArgs: ['local_groups'],
    );

    expect(quarantined, hasLength(1));
    expect(quarantined.single['candidate_owner_id'], isNull);
    expect(
      jsonDecode(quarantined.single['original_row']! as String)['id'],
      'legacy-group',
    );
    expect(await db.query('local_groups'), isEmpty);
    expect(
        (await db.rawQuery('PRAGMA user_version')).single['user_version'], 7);

    await migrated.close();
    final reopened = LocalDatabase.testing(
      databaseFactory: databaseFactoryFfi,
      databasePath: path,
    );
    expect(await (await reopened.database).query('cache_quarantine'),
        hasLength(1));
    await reopened.close();
  });
}
