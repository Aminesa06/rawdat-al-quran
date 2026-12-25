import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'scoped_local_database.dart';

/// Versioned, owner-scoped backup of operational offline data only.
/// Auth, profiles, secrets, settings and sync_queue are deliberately excluded.
class LocalBackupService {
  const LocalBackupService();

  static const int formatVersion = 1;
  static const List<String> tables = <String>[
    'local_groups',
    'local_group_instructors',
    'local_students',
    'local_weekly_schedules',
    'local_sessions',
    'local_attendance',
    'local_memorization',
    'local_ratings',
  ];

  Future<String> exportJson(ScopedLocalDatabase db) async {
    if (await db.hasQueueRowsForOwner()) {
      throw StateError(
        'لا يمكن إنشاء نسخة أثناء وجود عمليات مزامنة غير مستقرة. '
        'أكمل المزامنة أو عالجها أولًا.',
      );
    }
    final data = <String, dynamic>{};
    for (final table in tables) {
      data[table] = await db.query(table);
    }
    final payload = jsonEncode(<String, dynamic>{
      'format': 'rawdat_al_quran_local_backup',
      'version': formatVersion,
      'owner_user_id': db.ownerUserId,
      'tables': data,
    });
    return jsonEncode(<String, dynamic>{
      'format': 'rawdat_al_quran_local_backup',
      'version': formatVersion,
      'checksum': _crc32(payload),
      'payload': jsonDecode(payload),
    });
  }

  BackupPreview inspect(String contents, {required String ownerUserId}) {
    final root = jsonDecode(contents);
    if (root is! Map<String, dynamic> ||
        root['format'] != 'rawdat_al_quran_local_backup' ||
        root['version'] != formatVersion ||
        root['payload'] is! Map<String, dynamic>) {
      throw const FormatException('Unsupported backup format or version');
    }
    final payload = jsonEncode(root['payload']);
    if (root['checksum'] != _crc32(payload)) {
      throw const FormatException('Backup integrity check failed');
    }
    final payloadMap = root['payload'] as Map<String, dynamic>;
    if (payloadMap['owner_user_id'] != ownerUserId) {
      throw const FormatException('Backup belongs to another local user');
    }
    final tablesMap = payloadMap['tables'];
    if (tablesMap is! Map<String, dynamic>) {
      throw const FormatException('Backup tables are invalid');
    }
    final counts = <String, int>{};
    for (final table in tables) {
      final rows = tablesMap[table];
      if (rows is! List) throw FormatException('Invalid table: $table');
      counts[table] = rows.length;
    }
    return BackupPreview(formatVersion, counts);
  }

  Future<BackupPreview> restore(
    ScopedLocalDatabase db,
    String contents, {
    bool allowOnlyEmptyTarget = true,
  }) async {
    final preview = inspect(contents, ownerUserId: db.ownerUserId);
    if (await db.hasQueueRowsForOwner()) {
      throw StateError(
        'لا يمكن الاستعادة أثناء وجود عمليات مزامنة مرتبطة بالمستخدم الحالي.',
      );
    }
    final root = jsonDecode(contents) as Map<String, dynamic>;
    final payload = root['payload'] as Map<String, dynamic>;
    final tableData = payload['tables'] as Map<String, dynamic>;

    return db.transaction((txn) async {
      for (final table in tables) {
        final rows = tableData[table] as List;
        if (allowOnlyEmptyTarget && rows.isNotEmpty) {
          final existing = await db.query(table, limit: 1);
          if (existing.isNotEmpty) {
            throw StateError('Restore would overwrite existing $table data');
          }
        }
        for (final raw in rows) {
          final row = Map<String, Object?>.from(raw as Map);
          row.remove('owner_user_id');
          await txn.insert(table, row, conflictAlgorithm: ConflictAlgorithm.abort);
        }
      }
      return preview;
    });
  }

  String _crc32(String value) {
    var crc = 0xffffffff;
    for (final byte in utf8.encode(value)) {
      crc ^= byte;
      for (var i = 0; i < 8; i++) {
        crc = (crc >> 1) ^ (0xedb88320 & -(crc & 1));
      }
    }
    return (crc ^ 0xffffffff).toRadixString(16).padLeft(8, '0');
  }
}

class BackupPreview {
  const BackupPreview(this.version, this.rowCounts);
  final int version;
  final Map<String, int> rowCounts;
}
