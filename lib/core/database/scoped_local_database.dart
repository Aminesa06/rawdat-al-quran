import 'package:sqflite/sqflite.dart';

import 'local_database.dart';

/// Operational SQLite access bound to one verified application user.
///
/// Queue, app settings, migrations, and authentication profile storage are
/// intentionally not exposed through this class.
class ScopedLocalDatabase {
  ScopedLocalDatabase(this._localDatabase, String ownerUserId)
      : ownerUserId = ownerUserId.trim() {
    if (this.ownerUserId.isEmpty) {
      throw ArgumentError.value(ownerUserId, 'ownerUserId');
    }
  }

  final LocalDatabase _localDatabase;
  final String ownerUserId;
  bool _valid = true;
  int _generation = 0;

  static const Set<String> _operationalTables = <String>{
    'local_groups',
    'local_group_instructors',
    'local_students',
    'local_weekly_schedules',
    'local_sessions',
    'local_attendance',
    'local_memorization',
    'local_ratings',
  };

  void invalidate() {
    _valid = false;
    _generation++;
  }

  Future<List<Map<String, Object?>>> query(
    String table, {
    List<String>? columns,
    String? where,
    List<Object?>? whereArgs,
    String? orderBy,
    int? limit,
    int? offset,
  }) async {
    _checkTable(table);
    final generation = _generation;
    final db = await _localDatabase.database;
    _checkGeneration(generation);
    return db.query(
      table,
      columns: columns,
      where: _whereWithOwner(where),
      whereArgs: _argsWithOwner(whereArgs),
      orderBy: orderBy,
      limit: limit,
      offset: offset,
    );
  }

  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    _checkTable(table);
    final generation = _generation;
    final db = await _localDatabase.database;
    _checkGeneration(generation);
    return db.insert(
      table,
      _withOwner(values),
      conflictAlgorithm: conflictAlgorithm,
    );
  }

  Future<int> insertOwned(
    String table,
    Map<String, Object?> values, {
    ConflictAlgorithm? conflictAlgorithm,
  }) =>
      insert(table, values, conflictAlgorithm: conflictAlgorithm);

  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    _checkTable(table);
    final generation = _generation;
    final db = await _localDatabase.database;
    _checkGeneration(generation);
    return db.update(
      table,
      _withoutOwner(values),
      where: _whereWithOwner(where),
      whereArgs: _argsWithOwner(whereArgs),
      conflictAlgorithm: conflictAlgorithm,
    );
  }

  Future<int> delete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) async {
    _checkTable(table);
    final generation = _generation;
    final db = await _localDatabase.database;
    _checkGeneration(generation);
    return db.delete(
      table,
      where: _whereWithOwner(where),
      whereArgs: _argsWithOwner(whereArgs),
    );
  }

  Future<T> transaction<T>(
    Future<T> Function(ScopedLocalTransaction transaction) action,
  ) async {
    _checkValid();
    final generation = _generation;
    final db = await _localDatabase.database;
    _checkGeneration(generation);
    return db.transaction((txn) async {
      _checkGeneration(generation);
      final result = await action(ScopedLocalTransaction._(this, txn));
      _checkGeneration(generation);
      return result;
    });
  }

  Future<bool> hasQueueRowsForOwner() =>
      _localDatabase.hasQueueRowsForOwner(ownerUserId);

  ScopedLocalBatch batch() {
    _checkValid();
    return ScopedLocalBatch(this);
  }

  Future<List<Map<String, Object?>>> readGroupsForInstructor(
    String instructorId,
  ) async {
    _checkValid();
    final generation = _generation;
    final db = await _localDatabase.database;
    _checkGeneration(generation);
    return db.rawQuery(
      '''SELECT g.*
         FROM local_groups AS g
         INNER JOIN local_group_instructors AS gi
           ON gi.owner_user_id = g.owner_user_id
          AND gi.group_id = g.id
         WHERE g.owner_user_id = ? AND gi.instructor_id = ?
         ORDER BY g.name ASC''',
      <Object?>[ownerUserId, instructorId],
    );
  }

  Future<List<Map<String, Object?>>> readAttendanceForGroupUntil(
    String groupId,
    String untilDate,
  ) async {
    _checkValid();
    final generation = _generation;
    final db = await _localDatabase.database;
    _checkGeneration(generation);
    return db.rawQuery(
      '''SELECT a.*
         FROM local_attendance AS a
         INNER JOIN local_sessions AS s
           ON s.owner_user_id = a.owner_user_id
          AND s.id = a.session_id
         WHERE a.owner_user_id = ?
           AND s.group_id = ?
           AND s.session_date <= ?
         ORDER BY s.session_date DESC''',
      <Object?>[ownerUserId, groupId, untilDate],
    );
  }

  Future<List<Map<String, Object?>>> readConsecutiveAbsencesForGroup({
    required String groupId,
    required String beforeDate,
  }) async {
    _checkValid();
    final generation = _generation;
    final db = await _localDatabase.database;
    _checkGeneration(generation);
    return db.rawQuery(
      '''SELECT la.student_id, la.status, la.session_id,
                ls.session_date, ls.start_time, ls.allowed_ops
         FROM local_attendance AS la
         INNER JOIN local_sessions AS ls
           ON ls.owner_user_id = la.owner_user_id
          AND ls.id = la.session_id
         WHERE la.owner_user_id = ?
           AND ls.group_id = ?
           AND ls.session_date <= ?''',
      <Object?>[ownerUserId, groupId, beforeDate],
    );
  }

  void _checkValid() {
    if (!_valid) {
      throw StateError('The local database scope has been invalidated');
    }
  }

  void _checkGeneration(int generation) {
    _checkValid();
    if (_generation != generation) {
      throw StateError('The local database scope changed during the operation');
    }
  }

  void _checkTable(String table) {
    _checkValid();
    if (!_operationalTables.contains(table)) {
      throw ArgumentError.value(
          table, 'table', 'Not an operational cache table');
    }
  }

  Map<String, Object?> _withOwner(Map<String, Object?> values) {
    final supplied = values['owner_user_id'];
    if (supplied != null && supplied != ownerUserId) {
      throw StateError('The row owner does not match the active scope');
    }
    return <String, Object?>{...values, 'owner_user_id': ownerUserId};
  }

  Map<String, Object?> _withoutOwner(Map<String, Object?> values) {
    final supplied = values['owner_user_id'];
    if (supplied != null && supplied != ownerUserId) {
      throw StateError('The row owner does not match the active scope');
    }
    return <String, Object?>{...values}..remove('owner_user_id');
  }

  String _whereWithOwner(String? where) {
    if (where == null || where.trim().isEmpty) {
      return 'owner_user_id = ?';
    }
    return 'owner_user_id = ? AND ($where)';
  }

  List<Object?> _argsWithOwner(List<Object?>? whereArgs) => <Object?>[
        ownerUserId,
        ...?whereArgs,
      ];
}

class ScopedLocalTransaction {
  ScopedLocalTransaction._(this._scope, this._transaction);

  final ScopedLocalDatabase _scope;
  final Transaction _transaction;

  Future<int> insert(
    String table,
    Map<String, Object?> values, {
    ConflictAlgorithm? conflictAlgorithm,
  }) {
    _scope._checkTable(table);
    return _transaction.insert(
      table,
      _scope._withOwner(values),
      conflictAlgorithm: conflictAlgorithm,
    );
  }

  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) {
    _scope._checkTable(table);
    return _transaction.update(
      table,
      _scope._withoutOwner(values),
      where: _scope._whereWithOwner(where),
      whereArgs: _scope._argsWithOwner(whereArgs),
      conflictAlgorithm: conflictAlgorithm,
    );
  }

  Future<int> delete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) {
    _scope._checkTable(table);
    return _transaction.delete(
      table,
      where: _scope._whereWithOwner(where),
      whereArgs: _scope._argsWithOwner(whereArgs),
    );
  }

  /// Removes attendance rows written with the old "sessionId_studentId" id.
  /// The server id column is a UUID, so these rows can never be synced.
  Future<void> purgeInvalidAttendanceRecords() async {
    _scope._checkValid();
    await _transaction.delete(
      'sync_queue',
      where: "entity_type = 'attendance' AND instr(entity_id, '_') > 0 "
          'AND session_user_id = ?',
      whereArgs: <Object?>[_scope.ownerUserId],
    );
    await delete('local_attendance', where: "instr(id, '_') > 0");
  }

  /// Inserts a new queue operation as part of this transaction.
  /// Queue is deliberately not exposed through the generic operational API.
  Future<int> insertSyncQueueOperation(
    Map<String, Object?> values, {
    ConflictAlgorithm? conflictAlgorithm,
  }) {
    _scope._checkValid();
    final sessionUserId = values['session_user_id'];
    if (sessionUserId is! String ||
        sessionUserId.trim().isEmpty ||
        sessionUserId != _scope.ownerUserId) {
      throw StateError(
        'A queue operation must have the active scope owner as session_user_id',
      );
    }
    return _transaction.insert(
      'sync_queue',
      values,
      conflictAlgorithm: conflictAlgorithm,
    );
  }

  /// Acknowledges only the current scope owner's queue operation.
  /// This intentionally avoids exposing generic queue deletion.
  Future<int> acknowledgeSyncQueueOperation(String operationId) {
    _scope._checkValid();
    final normalizedId = operationId.trim();
    if (normalizedId.isEmpty) {
      throw ArgumentError.value(operationId, 'operationId');
    }
    return _transaction.delete(
      'sync_queue',
      where: 'operation_id = ? AND session_user_id = ?',
      whereArgs: <Object?>[normalizedId, _scope.ownerUserId],
    );
  }
}

class ScopedLocalBatch {
  ScopedLocalBatch(this._scope);

  final ScopedLocalDatabase _scope;
  final List<void Function(Batch)> _operations = <void Function(Batch)>[];

  void insert(
    String table,
    Map<String, Object?> values, {
    ConflictAlgorithm? conflictAlgorithm,
  }) {
    _scope._checkTable(table);
    final owned = _scope._withOwner(values);
    _operations.add((batch) => batch.insert(
          table,
          owned,
          conflictAlgorithm: conflictAlgorithm,
        ));
  }

  void update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) {
    _scope._checkTable(table);
    final owned = _scope._withoutOwner(values);
    final scopedWhere = _scope._whereWithOwner(where);
    final scopedArgs = _scope._argsWithOwner(whereArgs);
    _operations.add((batch) => batch.update(
          table,
          owned,
          where: scopedWhere,
          whereArgs: scopedArgs,
          conflictAlgorithm: conflictAlgorithm,
        ));
  }

  void delete(
    String table, {
    String? where,
    List<Object?>? whereArgs,
  }) {
    _scope._checkTable(table);
    final scopedWhere = _scope._whereWithOwner(where);
    final scopedArgs = _scope._argsWithOwner(whereArgs);
    _operations.add((batch) => batch.delete(
          table,
          where: scopedWhere,
          whereArgs: scopedArgs,
        ));
  }

  Future<List<Object?>> commit({
    bool noResult = false,
    bool continueOnError = false,
  }) async {
    _scope._checkValid();
    final generation = _scope._generation;
    final db = await _scope._localDatabase.database;
    // There is no await between this fence and batch.commit(). An
    // invalidation therefore cannot occur before the native batch starts.
    // Once started, SQLite cannot cancel the native commit.
    _scope._checkGeneration(generation);
    final batch = db.batch();
    for (final operation in _operations) {
      operation(batch);
    }
    return batch.commit(noResult: noResult, continueOnError: continueOnError);
  }
}
