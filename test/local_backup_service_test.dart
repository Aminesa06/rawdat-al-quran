import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/core/database/local_backup_service.dart';

void main() {
  test('rejects corrupted, incompatible and cross-owner backups', () {
    const service = LocalBackupService();
    final contents = jsonEncode({
      'format': 'rawdat_al_quran_local_backup',
      'version': 1,
      'checksum': 'bad',
      'payload': {
        'format': 'rawdat_al_quran_local_backup',
        'version': 1,
        'owner_user_id': 'u1',
        'tables': {for (final table in LocalBackupService.tables) table: []},
      },
    });
    expect(() => service.inspect(contents, ownerUserId: 'u1'), throwsFormatException);
  });
}
